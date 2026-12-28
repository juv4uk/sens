/* Драйвер базового вимірювання evaluator; компілюється лише TinyCC. */
#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
extern uint64_t seed_eval_call(uint64_t expression, uint64_t environment);
#define CALL_EVAL(expression, environment) seed_eval_call((expression), (environment))
#else
#include <time.h>
extern uint64_t eval(uint64_t expression, uint64_t environment);
#define CALL_EVAL(expression, environment) eval((expression), (environment))
#endif

extern const uint64_t seed_bench_expr;
extern const uint64_t seed_bench_env;
extern const uint64_t seed_bench_expected;

static volatile uint64_t result_sink;

static uint64_t now_ns(void) {
#ifdef _WIN32
    static LARGE_INTEGER frequency;
    LARGE_INTEGER counter;
    if (frequency.QuadPart == 0 && !QueryPerformanceFrequency(&frequency)) {
        return 0;
    }
    if (!QueryPerformanceCounter(&counter)) {
        return 0;
    }
    return (uint64_t)(((double)counter.QuadPart * 1000000000.0) /
                      (double)frequency.QuadPart);
#else
    struct timespec value;
    if (clock_gettime(CLOCK_MONOTONIC_RAW, &value) != 0) {
        return 0;
    }
    return (uint64_t)value.tv_sec * UINT64_C(1000000000) +
           (uint64_t)value.tv_nsec;
#endif
}

static int compare_double(const void *left, const void *right) {
    const double a = *(const double *)left;
    const double b = *(const double *)right;
    return (a > b) - (a < b);
}

static int parse_u64(const char *text, uint64_t *value) {
    char *end = NULL;
    unsigned long long parsed;
    if (text == NULL || *text == '\0') {
        return 0;
    }
    parsed = strtoull(text, &end, 10);
    if (end == text || *end != '\0' || parsed == 0) {
        return 0;
    }
    *value = (uint64_t)parsed;
    return 1;
}

int main(int argc, char **argv) {
    uint64_t iterations = UINT64_C(1000000);
    uint64_t warmup;
    uint64_t last = 0;
    unsigned repetitions = 9;
    unsigned sample;
    double samples[31];
    double median;
    double minimum;
    double maximum;
    uint64_t start;
    uint64_t finish;

    if (argc > 1 && !parse_u64(argv[1], &iterations)) {
        fprintf(stderr, "ПОМИЛКА: кількість ітерацій має бути додатним цілим числом\n");
        return 2;
    }
    if (argc > 2) {
        uint64_t parsed_repetitions;
        if (!parse_u64(argv[2], &parsed_repetitions) ||
            parsed_repetitions < 3 || parsed_repetitions > 31) {
            fprintf(stderr, "ПОМИЛКА: кількість повторів має бути в межах 3..31\n");
            return 2;
        }
        repetitions = (unsigned)parsed_repetitions;
    }
    if (argc > 3) {
        fprintf(stderr, "Використання: mccarthy-eval-benchmark [ітерації] [повтори]\n");
        return 2;
    }

    warmup = iterations / 10;
    if (warmup < 10000) {
        warmup = 10000;
    }
    if (warmup > 100000) {
        warmup = 100000;
    }

    for (uint64_t i = 0; i < warmup; ++i) {
        last = CALL_EVAL((uint64_t)(uintptr_t)&seed_bench_expr, seed_bench_env);
        if (last != seed_bench_expected) {
            fprintf(stderr, "ПОМИЛКА: evaluator повернув неправильне значення під час прогріву\n");
            return 1;
        }
    }

#ifdef _WIN32
    printf("timer=QueryPerformanceCounter\n");
#else
    printf("timer=CLOCK_MONOTONIC_RAW\n");
#endif
    printf("case=ATOM(QUOTE A) iterations=%llu repetitions=%u warmup=%llu\n",
           (unsigned long long)iterations, repetitions,
           (unsigned long long)warmup);
    printf("measured-region=повторні виклики eval; вираз статичний, друк поза циклом\n");

    for (sample = 0; sample < repetitions; ++sample) {
        start = now_ns();
        if (start == 0) {
            fprintf(stderr, "ПОМИЛКА: не вдалося прочитати монотонний таймер\n");
            return 3;
        }
        for (uint64_t i = 0; i < iterations; ++i) {
            last = CALL_EVAL((uint64_t)(uintptr_t)&seed_bench_expr, seed_bench_env);
        }
        finish = now_ns();
        if (finish <= start) {
            fprintf(stderr, "ПОМИЛКА: таймер не просунувся вперед\n");
            return 3;
        }
        if (last != seed_bench_expected) {
            fprintf(stderr, "ПОМИЛКА: evaluator повернув неправильне значення\n");
            return 1;
        }
        result_sink = last;
        samples[sample] = (double)(finish - start) / (double)iterations;
        printf("sample[%u]=%.2f ns/eval total_ns=%llu\n",
               sample + 1, samples[sample],
               (unsigned long long)(finish - start));
    }

    qsort(samples, repetitions, sizeof(samples[0]), compare_double);
    minimum = samples[0];
    maximum = samples[repetitions - 1];
    median = repetitions % 2
        ? samples[repetitions / 2]
        : (samples[repetitions / 2 - 1] + samples[repetitions / 2]) / 2.0;
    printf("SUMMARY min=%.2f ns/eval median=%.2f ns/eval max=%.2f ns/eval spread=%.2f%%\n",
           minimum, median, maximum,
           median > 0.0 ? ((maximum - minimum) / median) * 100.0 : 0.0);
    printf("result-check=PASS tagged-result=%llu sink=%llu\n",
           (unsigned long long)seed_bench_expected,
           (unsigned long long)result_sink);
    return 0;
}
