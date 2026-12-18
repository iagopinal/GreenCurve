#import "report.h"

#include <math.h>

NSString *wellName(int well)
{
    return [NSString stringWithFormat:@"%c%d", 'A' + well / COLS, well % COLS + 1];
}

NSString *wellNames(const Group *group)
{
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (int first = 0; first < group->count;) {
        int end = first + 1;
        while (end < group->count && group->wells[end] == group->wells[end - 1] + 1 &&
               group->wells[end] / COLS == group->wells[first] / COLS)
            end++;
        NSString *start = wellName(group->wells[first]);
        [parts addObject:end == first + 1 ? start :
            [NSString stringWithFormat:@"%@–%@", start, wellName(group->wells[end - 1])]];
        first = end;
    }
    return [parts componentsJoinedByString:@", "];
}

NSString *sampleStatus(Sample sample)
{
    switch (sample.range) {
        case BELOW_RANGE: return @"Below standards";
        case ABOVE_RANGE: return @"Above standards";
        default: return @"";
    }
}

static void label(NSString *value, CGFloat x, CGFloat y, CGFloat size, NSColor *color)
{
    [value drawAtPoint:NSMakePoint(x, y)
        withAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:size],
                         NSForegroundColorAttributeName: color}];
}

static void line(NSPoint a, NSPoint b, NSColor *color)
{
    [color setStroke];
    [NSBezierPath strokeLineFromPoint:a toPoint:b];
}

static void dot(NSPoint point, NSColor *color, CGFloat size)
{
    [color setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(point.x - size / 2, point.y - size / 2,
                                                     size, size)] fill];
}

static double tickStep(double span)
{
    double rough = span / 5;
    double power = pow(10, floor(log10(rough)));
    double unit = rough / power;
    return (unit <= 1 ? 1 : unit <= 2 ? 2 : unit <= 5 ? 5 : 10) * power;
}

@implementation Plot
- (void)drawRect:(NSRect)dirtyRect
{
    (void)dirtyRect;
    NSRect bounds = self.bounds;
    [NSColor.controlBackgroundColor setFill];
    NSRectFill(bounds);
    NSColor *ink = NSColor.labelColor;
    NSColor *muted = NSColor.secondaryLabelColor;
    if (!self.ready) {
        label(@"Open a workbook to plot the calibration and samples.", 24, NSMidY(bounds), 14, muted);
        return;
    }

    Assay assay = self.assay;
    NSColor *standards = NSColor.systemBlueColor;
    NSColor *samples = NSColor.systemTealColor;
    NSColor *outside = NSColor.systemOrangeColor;
    BOOL compact = NSWidth(bounds) < 650;
    NSRect area = NSMakeRect(64, 48, NSWidth(bounds) - 96, NSHeight(bounds) - (compact ? 123 : 105));
    double xMin = assay.standard[0], xMax = assay.standard[0];
    double yMin = 0, yMax = 0;
    for (int i = 0; i < assay.standardCount; i++) {
        xMin = fmin(xMin, assay.standard[i]);
        xMax = fmax(xMax, assay.standard[i]);
        yMax = fmax(yMax, assay.concentration[i]);
    }
    double fitMin = xMin, fitMax = xMax;
    for (int i = 0; i < assay.count; i++) {
        Sample sample = assay.samples[i];
        xMin = fmin(xMin, sample.reading);
        xMax = fmax(xMax, sample.reading);
        yMin = fmin(yMin, sample.mass);
        yMax = fmax(yMax, sample.mass);
    }
    yMin = fmin(yMin, assay.intercept + assay.slope * fitMin);
    yMax = fmax(yMax, assay.intercept + assay.slope * fitMax);

    double xPadding = (xMax - xMin) * 0.04;
    double yPadding = (yMax - yMin) * 0.07;
    xMin -= xPadding;
    xMax += xPadding;
    yMin -= yPadding;
    yMax += yPadding;
    NSPoint (^point)(double, double) = ^NSPoint(double x, double y) {
        return NSMakePoint(NSMinX(area) + (x - xMin) / (xMax - xMin) * NSWidth(area),
                           NSMinY(area) + (y - yMin) / (yMax - yMin) * NSHeight(area));
    };

    label(@"DNA concentration (ng/µL)", 16, NSMaxY(area) + 12, 12, ink);
    label(@"Mean fluorescence (RFU)", NSMidX(area) - 65, 9, 12, ink);
    double xStep = tickStep(xMax - xMin), yStep = tickStep(yMax - yMin);
    for (int tick = 0; tick < 6; tick++) {
        double x = (ceil(xMin / xStep) + tick) * xStep;
        if (x > xMax)
            break;
        CGFloat px = point(x, yMin).x;
        label([NSString stringWithFormat:@"%g", x], px - 12, NSMinY(area) - 18, 10, muted);
    }
    for (int tick = 0; tick < 6; tick++) {
        double y = (ceil(yMin / yStep) + tick) * yStep;
        if (y > yMax)
            break;
        CGFloat py = point(xMin, y).y;
        line(NSMakePoint(NSMinX(area), py), NSMakePoint(NSMaxX(area), py), NSColor.gridColor);
        label([NSString stringWithFormat:@"%g", y], 16, py - 7, 10, muted);
    }
    line(NSMakePoint(NSMinX(area), NSMinY(area)), NSMakePoint(NSMaxX(area), NSMinY(area)), muted);
    line(NSMakePoint(NSMinX(area), NSMinY(area)), NSMakePoint(NSMinX(area), NSMaxY(area)), muted);
    line(point(fitMin, assay.intercept + assay.slope * fitMin),
         point(fitMax, assay.intercept + assay.slope * fitMax), muted);
    for (int i = 0; i < assay.count; i++) {
        Sample sample = assay.samples[i];
        dot(point(sample.reading, sample.mass), sample.range == IN_RANGE ? samples : outside, 6);
    }
    for (int i = 0; i < assay.standardCount; i++)
        dot(point(assay.standard[i], assay.concentration[i]), standards, 8);

    CGFloat fitY = NSHeight(bounds) - 22;
    CGFloat legendY = fitY - (compact ? 19 : 0);
    CGFloat legendX = NSWidth(bounds) - 296;
    dot(NSMakePoint(legendX, legendY), standards, 8);
    label(@"Standards", legendX + 9, legendY - 7, 11, ink);
    dot(NSMakePoint(legendX + 83, legendY), samples, 6);
    label(@"Samples", legendX + 92, legendY - 7, 11, ink);
    dot(NSMakePoint(legendX + 155, legendY), outside, 6);
    label(@"Outside standard range", legendX + 164, legendY - 7, 11, ink);
    label([NSString stringWithFormat:@"Fit    ng/µL = %.5g × RFU %+.5g    R² = %.4f",
           assay.slope, assay.intercept, assay.r2], 16, fitY - 7, 12, ink);
}
@end

enum { FIRST_DILUTION_COLUMN = 4, STATUS_COLUMN = FIRST_DILUTION_COLUMN + TARGETS * VOLUMES };

static const CGFloat columnWidths[] = {83, 53, 42, 40, 44, 44, 44, 44, 44, 44, 78};
static const CGFloat margin = 26;
static const CGFloat bottom = 38;
static const CGFloat tableWidth = 560;
static const CGFloat continuedTableTop = 674;

static NSArray<NSString *> *reportRow(const Layout *layout, Sample sample, BOOL incomplete,
                                      NSArray<NSString *> *names, int volume)
{
    NSMutableArray<NSString *> *row = [NSMutableArray arrayWithArray:@[
        names[sample.group], wellNames(&layout->samples[sample.group]),
        incomplete ? @"" : [NSString stringWithFormat:@"%.4g", sample.mass],
        incomplete ? @"" : [NSString stringWithFormat:@"%.4g", sample.molarity]
    ]];
    for (int t = 1; t <= TARGETS; t++) {
        double stock, diluent;
        if (incomplete)
            [row addObjectsFromArray:@[@"", @""]];
        else if (dilution(sample, t, volume, &stock, &diluent))
            [row addObjectsFromArray:@[[NSString stringWithFormat:@"%.1f", stock],
                                       [NSString stringWithFormat:@"%.1f", diluent]]];
        else
            [row addObjectsFromArray:@[@"—", @"—"]];
    }
    [row addObject:incomplete ? @"Incomplete" : sampleStatus(sample)];
    return row;
}

static CGFloat tableRowHeight(NSArray<NSString *> *row, NSDictionary *attributes)
{
    CGFloat height = 16;
    for (NSUInteger i = 0; i < row.count; i++) {
        NSRect size = [row[i] boundingRectWithSize:NSMakeSize(columnWidths[i] - 8, CGFLOAT_MAX)
            options:NSStringDrawingUsesLineFragmentOrigin attributes:attributes];
        height = fmax(height, ceil(size.size.height) + 5);
    }
    return fmin(height, continuedTableTop - bottom - 34);
}

static void drawTableRow(NSArray<NSString *> *row, CGFloat top, CGFloat height,
                         NSDictionary *attributes, NSArray<NSColor *> *fills, NSColor *rule)
{
    CGFloat x = margin;
    for (NSUInteger i = 0; i < row.count; i++) {
        BOOL volume = i >= FIRST_DILUTION_COLUMN && i < STATUS_COLUMN;
        NSUInteger fill = volume ? 1 + (i - FIRST_DILUTION_COLUMN) % VOLUMES : 0;
        [fills[fill] setFill];
        NSRectFill(NSMakeRect(x, top - height, columnWidths[i], height));
        [row[i] drawWithRect:NSMakeRect(x + 4, top - height + 2, columnWidths[i] - 8, height - 4)
                     options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine
                  attributes:attributes];
        if (i > 0)
            line(NSMakePoint(x, top - height), NSMakePoint(x, top), rule);
        x += columnWidths[i];
    }
}

static void drawTableHeader(CGFloat top, NSDictionary *heading, NSArray<NSColor *> *fills, NSColor *rule)
{
    NSArray *headers = @[@"Sample name", @"Wells", @"ng/µL", @"nM",
                         @"Stock", @"Diluent", @"Stock", @"Diluent", @"Stock", @"Diluent", @"Status"];
    [fills[0] setFill];
    NSRectFill(NSMakeRect(margin, top - 16, tableWidth, 16));
    CGFloat x = margin;
    for (int col = 0; col < FIRST_DILUTION_COLUMN; col++)
        x += columnWidths[col];
    for (int target = 0; target < TARGETS; target++) {
        CGFloat width = columnWidths[FIRST_DILUTION_COLUMN + target * VOLUMES] * 2;
        NSString *title = [NSString stringWithFormat:@"%d nM", target + 1];
        CGFloat titleWidth = [title sizeWithAttributes:heading].width;
        [title drawAtPoint:NSMakePoint(x + (width - titleWidth) / 2, top - 13) withAttributes:heading];
        line(NSMakePoint(x, top - 16), NSMakePoint(x, top), rule);
        x += width;
    }
    line(NSMakePoint(x, top - 16), NSMakePoint(x, top), rule);
    drawTableRow(headers, top - 16, 18, heading, fills, rule);
    line(NSMakePoint(margin, top - 34), NSMakePoint(margin + tableWidth, top - 34), rule);
}

static void beginReportPage(CGContextRef context, CGRect page, NSString *source, NSColor *muted)
{
    CGPDFContextBeginPage(context, NULL);
    [NSColor.whiteColor setFill];
    NSRectFill(page);
    label(@"GreenCurve dilution report", margin, 750, 20, NSColor.blackColor);
    [source drawInRect:NSMakeRect(margin, 730, tableWidth, 16)
        withAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:10],
                         NSForegroundColorAttributeName: muted}];
}

NSData *reportPDF(NSString *source, const Layout *layout, const Assay *assay, NSArray<NSString *> *names)
{
    NSMutableData *data = [NSMutableData data];
    CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData((__bridge CFMutableDataRef)data);
    if (!consumer)
        return nil;
    CGRect page = CGRectMake(0, 0, 612, 792);
    CGContextRef context = CGPDFContextCreate(consumer, &page, NULL);
    CGDataConsumerRelease(consumer);
    if (!context)
        return nil;

    [[NSAppearance appearanceNamed:NSAppearanceNameAqua] performAsCurrentDrawingAppearance:^{
        NSColor *ink = NSColor.blackColor;
        NSColor *muted = [NSColor colorWithWhite:0.28 alpha:1];
        NSColor *rule = [NSColor colorWithWhite:0.76 alpha:1];
        NSDictionary *body = @{NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:8.5
            weight:NSFontWeightRegular], NSForegroundColorAttributeName: ink};
        NSDictionary *heading = @{NSFontAttributeName: [NSFont systemFontOfSize:8.5
            weight:NSFontWeightSemibold], NSForegroundColorAttributeName: ink};
        NSArray *headerFill = @[[NSColor colorWithWhite:0.92 alpha:1],
            [NSColor colorWithSRGBRed:0.86 green:0.91 blue:0.97 alpha:1],
            [NSColor colorWithSRGBRed:0.89 green:0.95 blue:0.92 alpha:1]];
        NSArray *rowFill = @[NSColor.whiteColor,
            [NSColor colorWithSRGBRed:0.96 green:0.98 blue:1 alpha:1],
            [NSColor colorWithSRGBRed:0.96 green:0.99 blue:0.97 alpha:1]];
        NSArray *stripeFill = @[[NSColor colorWithWhite:0.965 alpha:1],
            [NSColor colorWithSRGBRed:0.92 green:0.95 blue:0.99 alpha:1],
            [NSColor colorWithSRGBRed:0.93 green:0.97 blue:0.94 alpha:1]];

        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:context flipped:NO];
        int number = 1, total = assay->count + assay->missing;
        // Each final volume starts a new section on a fresh page.
        for (int v = 0; v < VOLUMES; v++) {
            int index = 0;
            BOOL sectionStart = YES;
            do {
                beginReportPage(context, page, source, muted);
                CGFloat top = continuedTableTop;
                NSString *section = [NSString stringWithFormat:@"%.1f µL dilutions%@",
                    (double)finalVolumes[v], sectionStart ? @"" : @" (continued)"];
                NSDictionary *sectionStyle = @{
                    NSFontAttributeName: [NSFont systemFontOfSize:14 weight:NSFontWeightSemibold],
                    NSForegroundColorAttributeName: ink
                };
                [section drawAtPoint:NSMakePoint(margin, top + 30) withAttributes:sectionStyle];
                CGFloat headingWidth = [section sizeWithAttributes:sectionStyle].width;
                label([NSString stringWithFormat:@"%d complete, %d incomplete", assay->count, assay->missing],
                      margin + headingWidth + 14, top + 32, 10, muted);
                sectionStart = NO;
                label(@"Stock and diluent volumes are in µL. DNA length is 300 bp.", margin, top + 16, 9, muted);
                label(@"A dash indicates stock below the dilution target.", margin, top + 4, 9, muted);
                drawTableHeader(top, heading, headerFill, rule);
                top -= 34;
                if (total == 0)
                    label(@"No sample readings were found in the assigned wells.", margin, top - 20, 9, muted);

                for (; index < total; index++) {
                    BOOL incomplete = index >= assay->count;
                    Sample sample = incomplete ? assay->incomplete[index - assay->count] : assay->samples[index];
                    NSArray<NSString *> *row = reportRow(layout, sample, incomplete, names, finalVolumes[v]);
                    CGFloat height = tableRowHeight(row, body);
                    if (top - height < bottom)
                        break;
                    drawTableRow(row, top, height, body, index % 2 ? stripeFill : rowFill, rule);
                    top -= height;
                }
                label([NSString stringWithFormat:@"Page %d", number++], 548, 17, 9, muted);
                CGPDFContextEndPage(context);
            } while (index < total);
        }
        beginReportPage(context, page, source, muted);
        label(@"Calibration scatterplot", margin, 700, 14, ink);
        Plot *plot = [[Plot alloc] initWithFrame:NSMakeRect(0, 0, tableWidth, 372)];
        plot.assay = *assay;
        plot.ready = YES;
        CGContextSaveGState(context);
        CGContextTranslateCTM(context, margin, 316);
        [plot drawRect:plot.bounds];
        CGContextRestoreGState(context);
        label([NSString stringWithFormat:@"Page %d", number], 548, 17, 9, muted);
        CGPDFContextEndPage(context);

        [NSGraphicsContext restoreGraphicsState];
    }];
    CGPDFContextClose(context);
    CGContextRelease(context);
    return [data copy];
}
