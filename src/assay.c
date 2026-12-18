#include "assay.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

const double concentrations[ROWS] = {0, 5, 10, 20, 30, 40, 50, 60};
const int finalVolumes[VOLUMES] = {20, 100};

void defaultLayout(Layout *layout, int standards, int replicates)
{
    memset(layout, 0, sizeof *layout);
    if (standards < 1 || standards >= COLS || replicates < 1 || replicates > COLS - standards)
        return;

    layout->standardCount = ROWS;
    for (int row = 0; row < ROWS; row++) {
        Group *group = &layout->standards[row];
        group->concentration = concentrations[row];
        for (int col = 0; col < standards; col++)
            group->wells[group->count++] = row * COLS + col;
    }
    for (int first = standards; first < COLS; first += replicates) {
        for (int row = 0; row < ROWS; row++) {
            Group *group = &layout->samples[layout->sampleCount++];
            for (int col = first; col < first + replicates && col < COLS; col++)
                group->wells[group->count++] = row * COLS + col;
        }
    }
}

static Well readWell(const Well plate[ROWS][COLS], int well)
{
    return plate[well / COLS][well % COLS];
}

int analyze(const Well plate[ROWS][COLS], const Layout *layout, int standards, int replicates,
            Assay *result, char *error, unsigned errorSize)
{
    *result = (Assay){0};
    if (standards < 1 || replicates < 1 || standards > WELLS || replicates > WELLS) {
        snprintf(error, errorSize, "Enter replicate counts between 1 and 96.");
        return 0;
    }
    int count = layout->standardCount;
    if (count < 2) {
        snprintf(error, errorSize, "Assign at least two standards in Plate Layout.");
        return 0;
    }
    double xMean = 0, yMean = 0;
    double low = INFINITY, high = -INFINITY;
    result->standardCount = count;
    for (int i = 0; i < count; i++) {
        const Group *group = &layout->standards[i];
        int first = group->wells[0];
        if (group->count != standards) {
            snprintf(error, errorSize, "Standard at %c%d must have %d replicates.",
                     'A' + first / COLS, first % COLS + 1, standards);
            return 0;
        }
        double sum = 0;
        for (int j = 0; j < group->count; j++) {
            int id = group->wells[j];
            Well well = readWell(plate, id);
            if (well.kind != READING) {
                snprintf(error, errorSize, "Standard well %c%d needs a numeric reading.", 'A' + id / COLS, id % COLS + 1);
                return 0;
            }
            sum += well.reading;
        }
        double mean = sum / standards;
        result->standard[i] = mean;
        result->concentration[i] = group->concentration;
        xMean += mean / count;
        yMean += group->concentration / count;
        low = fmin(low, mean);
        high = fmax(high, mean);
    }

    double xx = 0, xy = 0, yy = 0;
    for (int i = 0; i < count; i++) {
        double dx = result->standard[i] - xMean;
        double dy = result->concentration[i] - yMean;
        xx += dx * dx;
        xy += dx * dy;
        yy += dy * dy;
    }
    if (xx <= 0 || xy <= 0 || !isfinite(xx) || !isfinite(xy) || !isfinite(yy)) {
        snprintf(error, errorSize, "The standards must produce a finite, positive calibration slope.");
        return 0;
    }
    result->slope = xy / xx;
    result->intercept = yMean - result->slope * xMean;
    double correlation = xy / sqrt(xx) / sqrt(yy);
    result->r2 = correlation * correlation;

    for (int i = 0; i < layout->sampleCount; i++) {
        const Group *group = &layout->samples[i];
        int present = 0, numeric = 0;
        double sum = 0;
        for (int j = 0; j < group->count; j++) {
            Well well = readWell(plate, group->wells[j]);
            present += well.kind != EMPTY;
            if (well.kind == READING) {
                numeric++;
                sum += well.reading;
            }
        }
        if (!present)
            continue;
        Sample sample = {.group = i};
        if (group->count != replicates || numeric != replicates || !isfinite(sum)) {
            result->incomplete[result->missing++] = sample;
            continue;
        }
        sample.reading = sum / replicates;
        sample.mass = result->intercept + result->slope * sample.reading;
        sample.molarity = sample.mass * (1000000.0 / (660.0 * 300.0));
        if (!isfinite(sample.molarity)) {
            result->incomplete[result->missing++] = sample;
            continue;
        }
        sample.range = sample.reading < low ? BELOW_RANGE :
                       sample.reading > high ? ABOVE_RANGE : IN_RANGE;
        result->samples[result->count++] = sample;
    }
    return 1;
}

int dilution(Sample sample, int target, int volume, double *stock, double *diluent)
{
    if (sample.molarity < target)
        return 0;
    double stockTenths = round(10.0 * volume * target / sample.molarity);
    *stock = stockTenths / 10.0;
    *diluent = (10.0 * volume - stockTenths) / 10.0;
    return 1;
}
