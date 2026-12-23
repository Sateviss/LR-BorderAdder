/*
 * focal: estimates a photo's focal length from its pixels with the LiteCalib network.
 *
 * Usage: focal <model.onnx> <rgb-file> <width> <height>
 *
 * The RGB file holds width * height * 3 bytes, already cropped and resized the way the
 * network expects. Prints one line, for example:
 *   focal_px=612.4 hfov_deg=35.5 vfov_deg=24.5 residual_deg=0.61 rays_used=50
 */

#ifdef _WIN32
#define _CRT_SECURE_NO_WARNINGS
#endif

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "onnxruntime_c_api.h"

#ifdef _WIN32
#include <wchar.h>
typedef wchar_t PathChar;
#define MAIN wmain
#define OPEN_BINARY(path) _wfopen(path, L"rb")
#define PARSE_INT(text) wcstol(text, NULL, 10)
#else
typedef char PathChar;
#define MAIN main
#define OPEN_BINARY(path) fopen(path, "rb")
#define PARSE_INT(text) strtol(text, NULL, 10)
#endif

#define GRID 5
#define POINTS (GRID * GRID)
#define ANGLES (2 * POINTS)
#define PATCH 14
#define DEGREES 57.29577951308232

/* Lightroom keeps every core busy during an export; more threads would slow both down. */
#define THREADS 2

typedef struct {
	double focal;    /* in input pixels */
	double residual; /* RMS angle between the predicted and fitted directions, in degrees */
	int used;        /* angles kept by the robust fit */
} Fit;

static int fail(const char *message)
{
	fprintf(stderr, "focal: %s\n", message);
	return 1;
}

static int compareDoubles(const void *a, const void *b)
{
	double x = *(const double *)a, y = *(const double *)b;
	return (x > y) - (x < y);
}

static double median(const double *values, int count)
{
	double sorted[ANGLES];
	memcpy(sorted, values, count * sizeof *values);
	qsort(sorted, count, sizeof *sorted, compareDoubles);
	return count % 2 ? sorted[count / 2] : 0.5 * (sorted[count / 2 - 1] + sorted[count / 2]);
}

/*
 * The network predicts atan2(X, Z) and atan2(Y, Z) on a grid that runs from border to border,
 * corners included, row by row. For a pinhole camera centred on the image each angle is
 * atan(offset / focal), so every angle gives one linear equation in 1 / focal.
 */
static int fitPinhole(const float *theta, int width, int height, Fit *fit)
{
	double offset[ANGLES], angle[ANGLES], ratio[ANGLES], error[ANGLES], weight[ANGLES];
	int count = 0, usable = 0, i, round;

	for (i = 0; i < ANGLES; i++) {
		int horizontal = i < POINTS;
		int point = i % POINTS;
		int step = horizontal ? point % GRID : point / GRID;
		double half = 0.5 * (horizontal ? width : height);
		double position = half * (2.0 * step / (GRID - 1) - 1.0);

		if (!isfinite(theta[i]))
			return 0;
		offset[count] = position;
		angle[count] = theta[i];
		weight[count] = 1.0;
		count++;
	}

	/* The middle row and column say nothing about the focal length. */
	for (i = 0; i < count; i++)
		if (offset[i] != 0.0 && fabs(angle[i]) < 1.5)
			ratio[usable++] = tan(angle[i]) / offset[i];
	if (usable < ANGLES / 2)
		return 0;

	double inverse = median(ratio, usable);
	for (round = 0; round < 10; round++) {
		double top = 0.0, bottom = 0.0, scale, sorted[ANGLES];

		if (!(inverse > 0.0))
			return 0;
		for (i = 0; i < count; i++) {
			error[i] = angle[i] - atan(offset[i] * inverse);
			sorted[i] = fabs(error[i]);
		}
		/* Huber weights: directions that disagree with most others count for less. */
		scale = 1.5 * 1.4826 * median(sorted, count);
		for (i = 0; i < count; i++) {
			double slope = offset[i] / (1.0 + offset[i] * offset[i] * inverse * inverse);
			weight[i] = fabs(error[i]) <= scale ? 1.0 : scale / fabs(error[i]);
			top += weight[i] * slope * error[i];
			bottom += weight[i] * slope * slope;
		}
		inverse += top / bottom;
	}
	if (!(inverse > 0.0) || !isfinite(inverse))
		return 0;

	double sum = 0.0;
	fit->used = 0;
	for (i = 0; i < count; i++) {
		double difference = angle[i] - atan(offset[i] * inverse);
		sum += difference * difference;
		fit->used += weight[i] == 1.0;
	}
	fit->focal = 1.0 / inverse;
	/* Two angles make up one direction. */
	fit->residual = DEGREES * sqrt(sum / POINTS);
	return 1;
}

static float *readImage(const PathChar *path, size_t width, size_t height)
{
	size_t pixels = width * height, i;
	unsigned char *bytes = malloc(pixels * 3 + 1);
	float *planes = malloc(pixels * 3 * sizeof *planes);
	FILE *file = OPEN_BINARY(path);
	size_t got = 0;

	if (file && bytes)
		got = fread(bytes, 1, pixels * 3 + 1, file);
	if (file)
		fclose(file);
	if (!bytes || !planes || got != pixels * 3) {
		free(bytes);
		free(planes);
		return NULL;
	}
	for (i = 0; i < pixels; i++) {
		planes[i] = bytes[3 * i] / 255.0f;
		planes[pixels + i] = bytes[3 * i + 1] / 255.0f;
		planes[2 * pixels + i] = bytes[3 * i + 2] / 255.0f;
	}
	free(bytes);
	return planes;
}

static const OrtApi *ort;

/* Prints and clears an onnxruntime error. */
static int failed(OrtStatus *status)
{
	if (!status)
		return 0;
	fprintf(stderr, "focal: %s\n", ort->GetErrorMessage(status));
	ort->ReleaseStatus(status);
	return 1;
}

static int predict(const PathChar *model, float *image, int width, int height, float *theta)
{
	const char *inputs[] = { "image" };
	const char *outputs[] = { "theta" };
	int64_t shape[] = { 1, 3, height, width };
	size_t bytes = (size_t)width * height * 3 * sizeof *image, count = 0;
	OrtEnv *env = NULL;
	OrtSessionOptions *options = NULL;
	OrtSession *session = NULL;
	OrtMemoryInfo *memory = NULL;
	OrtValue *input = NULL, *output = NULL;
	OrtTensorTypeAndShapeInfo *info = NULL;
	float *values = NULL;
	int ok = 0;

	if (failed(ort->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "focal", &env))
		|| failed(ort->CreateSessionOptions(&options))
		|| failed(ort->SetIntraOpNumThreads(options, THREADS))
		|| failed(ort->SetInterOpNumThreads(options, 1))
		|| failed(ort->CreateSession(env, model, options, &session))
		|| failed(ort->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &memory))
		|| failed(ort->CreateTensorWithDataAsOrtValue(memory, image, bytes, shape, 4,
			ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &input))
		|| failed(ort->Run(session, NULL, inputs, (const OrtValue *const *)&input, 1, outputs, 1, &output))
		|| failed(ort->GetTensorTypeAndShape(output, &info))
		|| failed(ort->GetTensorShapeElementCount(info, &count))
		|| failed(ort->GetTensorMutableData(output, (void **)&values)))
		goto done;
	if (count != ANGLES) {
		fail("the model's output is not a 5x5 grid of directions");
		goto done;
	}
	memcpy(theta, values, ANGLES * sizeof *theta);
	ok = 1;

done:
	if (info) ort->ReleaseTensorTypeAndShapeInfo(info);
	if (output) ort->ReleaseValue(output);
	if (input) ort->ReleaseValue(input);
	if (memory) ort->ReleaseMemoryInfo(memory);
	if (session) ort->ReleaseSession(session);
	if (options) ort->ReleaseSessionOptions(options);
	if (env) ort->ReleaseEnv(env);
	return ok;
}

#ifndef FOCAL_TEST
int MAIN(int argc, PathChar **argv)
{
	float theta[ANGLES];
	float *image;
	long width, height;
	Fit fit;
	int ok;

	if (argc != 5)
		return fail("usage: focal <model.onnx> <rgb-file> <width> <height>");
	width = PARSE_INT(argv[3]);
	height = PARSE_INT(argv[4]);
	if (width < 8 * PATCH || width > 64 * PATCH || width % PATCH
		|| height < 8 * PATCH || height > 64 * PATCH || height % PATCH)
		return fail("width and height must be multiples of 14 between 112 and 896");

	image = readImage(argv[2], width, height);
	if (!image)
		return fail("cannot read the RGB file, or its size does not match the width and height");

	ort = OrtGetApiBase()->GetApi(ORT_API_VERSION);
	if (!ort) {
		free(image);
		return fail("the onnxruntime library is older than this program");
	}
	ok = predict(argv[1], image, width, height, theta);
	free(image);
	if (!ok)
		return 1;

#ifdef FOCAL_DUMP
	for (int i = 0; i < ANGLES; i++)
		fprintf(stderr, "%.5f%c", theta[i], i % POINTS == POINTS - 1 ? '\n' : ' ');
#endif
	if (!fitPinhole(theta, width, height, &fit))
		return fail("the predicted directions do not fit any focal length");
	printf("focal_px=%.2f hfov_deg=%.3f vfov_deg=%.3f residual_deg=%.4f rays_used=%d\n",
		fit.focal,
		2.0 * DEGREES * atan(0.5 * width / fit.focal),
		2.0 * DEGREES * atan(0.5 * height / fit.focal),
		fit.residual, fit.used);
	return 0;
}
#endif
