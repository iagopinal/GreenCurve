#ifndef GREENCURVE_ASSAY_H
#define GREENCURVE_ASSAY_H

enum { ROWS = 8, COLS = 12, WELLS = ROWS * COLS, TARGETS = 3, VOLUMES = 2 };
enum { EMPTY, READING, INVALID };
enum { IN_RANGE, BELOW_RANGE, ABOVE_RANGE };

typedef struct {
    double reading;
    int kind;
} Well;

typedef struct {
    int wells[COLS];
    int count;
    double concentration;
} Group;

typedef struct {
    Group standards[ROWS], samples[WELLS];
    int standardCount, sampleCount;
} Layout;

typedef struct {
    int group, range;
    double reading, mass, molarity;
} Sample;

typedef struct {
    double standard[WELLS], concentration[WELLS], slope, intercept, r2;
    int standardCount;
    Sample samples[WELLS], incomplete[WELLS];
    int count, missing;
} Assay;

extern const double concentrations[ROWS];
extern const int finalVolumes[VOLUMES];

void defaultLayout(Layout *layout, int standards, int replicates);
int analyze(const Well plate[ROWS][COLS], const Layout *layout, int standards, int replicates,
            Assay *result, char *error, unsigned errorSize);
int dilution(Sample sample, int target, int volume, double *stock, double *diluent);

#endif
