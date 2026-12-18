#import <Cocoa/Cocoa.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "workbook.h"
#import "report.h"

#include <math.h>

static NSString *csvField(NSString *value)
{
    return [NSString stringWithFormat:@"\"%@\"",
            [value stringByReplacingOccurrencesOfString:@"\"" withString:@"\"\""]];
}

@interface ResultsDocumentView : NSView
@end

@implementation ResultsDocumentView
- (BOOL)isFlipped { return YES; }
@end

@interface DilutionColumn : NSTableColumn
@property int target;
@property int finalVolume;
@property BOOL stock;
@end

@implementation DilutionColumn
@end

static void drawHeaderText(NSString *text, NSRect frame, BOOL centered, NSFontWeight weight)
{
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
    paragraph.alignment = centered ? NSTextAlignmentCenter : NSTextAlignmentLeft;
    paragraph.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *attributes = @{
        NSFontAttributeName: [NSFont systemFontOfSize:10.5 weight:weight],
        NSForegroundColorAttributeName: NSColor.labelColor,
        NSParagraphStyleAttributeName: paragraph
    };
    CGFloat height = [text sizeWithAttributes:attributes].height;
    [text drawInRect:NSMakeRect(NSMinX(frame) + 4, NSMidY(frame) - height / 2,
                              NSWidth(frame) - 8, height) withAttributes:attributes];
}

@interface DilutionTableHeader : NSTableHeaderView
@end

@implementation DilutionTableHeader
- (BOOL)isFlipped { return YES; }

- (void)drawRect:(NSRect)dirtyRect
{
    [NSColor.controlBackgroundColor setFill];
    NSRectFill(dirtyRect);
    NSArray<NSTableColumn *> *columns = self.tableView.tableColumns;
    CGFloat tier = floor(NSHeight(self.bounds) / 2);
    for (NSUInteger i = 0; i < columns.count; i++) {
        NSTableColumn *column = columns[i];
        NSRect frame = [self headerRectOfColumn:(NSInteger)i];
        if ([column isKindOfClass:DilutionColumn.class]) {
            DilutionColumn *part = (DilutionColumn *)column;
            NSRect lower = NSMakeRect(NSMinX(frame), tier, NSWidth(frame), NSHeight(frame) - tier);
            NSColor *color = part.stock ? NSColor.systemBlueColor : NSColor.systemTealColor;
            [[color colorWithAlphaComponent:0.10] setFill];
            NSRectFillUsingOperation(lower, NSCompositingOperationSourceOver);
            drawHeaderText(part.stock ? @"Stock" : @"Diluent", lower, YES, NSFontWeightRegular);
            if (part.stock) {
                NSRect pair = NSUnionRect(frame, [self headerRectOfColumn:(NSInteger)i + 1]);
                NSRect upper = NSMakeRect(NSMinX(pair), 0, NSWidth(pair), tier);
                NSColor *shade = part.finalVolume == finalVolumes[0] ?
                    NSColor.underPageBackgroundColor : NSColor.windowBackgroundColor;
                [shade setFill];
                NSRectFillUsingOperation(upper, NSCompositingOperationSourceOver);
                NSString *title = [NSString stringWithFormat:@"%d nM · %d µL", part.target, part.finalVolume];
                drawHeaderText(title, upper, YES, NSFontWeightSemibold);
                [NSColor.separatorColor setFill];
                NSRectFillUsingOperation(NSMakeRect(NSMinX(upper), NSMaxY(upper) - 1, NSWidth(upper), 1),
                                         NSCompositingOperationSourceOver);
            }
            [NSColor.separatorColor setFill];
            CGFloat y = part.stock ? 0 : tier;
            NSRectFillUsingOperation(NSMakeRect(NSMinX(frame), y, 1, NSHeight(frame) - y),
                                     NSCompositingOperationSourceOver);
        } else {
            drawHeaderText(column.title, frame, NO, NSFontWeightSemibold);
            [NSColor.separatorColor setFill];
            NSRectFillUsingOperation(NSMakeRect(NSMinX(frame), 0, 1, NSHeight(frame)),
                                     NSCompositingOperationSourceOver);
        }
    }
    [NSColor.separatorColor setFill];
    NSRectFillUsingOperation(NSMakeRect(NSMinX(self.bounds), NSMaxY(self.bounds) - 1, NSWidth(self.bounds), 1),
                             NSCompositingOperationSourceOver);
}
@end

@interface App : NSObject <NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate>
@end

@implementation App {
    NSWindow *_window;
    NSTextField *_standards, *_replicates, *_status;
    NSStepper *_standardStepper, *_sampleStepper;
    NSButton *_csv, *_pdf;
    NSTableView *_table;
    NSLayoutConstraint *_tableHeight;
    Plot *_plot;
    NSURL *_source, *_reportURL;
    Well _plate[ROWS][COLS];
    Assay _result;
    BOOL _ready;
    Layout _layout;
    NSMutableDictionary<NSString *, NSString *> *_sampleNames;
    NSArray<NSString *> *_names;
    NSArray<NSButton *> *_wellButtons;
    NSTextField *_groupValue, *_valueLabel, *_groupStatus, *_plateMessage;
    NSInteger _activeGroup;
    BOOL _activeStandard;
    double _standardValues[ROWS];
    int _layoutStandards, _layoutReplicates;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    (void)notification;
    NSMenu *menu = [NSMenu new];
    NSMenuItem *app = [NSMenuItem new];
    NSMenuItem *file = [NSMenuItem new];
    [menu addItem:app];
    [menu addItem:file];
    app.submenu = [NSMenu new];
    file.submenu = [[NSMenu alloc] initWithTitle:@"File"];
    [app.submenu addItemWithTitle:@"Quit GreenCurve" action:@selector(terminate:) keyEquivalent:@"q"];
    [file.submenu addItemWithTitle:@"Open Workbook…" action:@selector(openWorkbook:) keyEquivalent:@"o"].target = self;
    NSApp.mainMenu = menu;
    NSURL *iconURL = [NSBundle.mainBundle URLForResource:@"GreenCurve" withExtension:@"icns"];
    if (iconURL)
        NSApp.applicationIconImage = [[NSImage alloc] initWithContentsOfURL:iconURL];

    NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                              NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
    CGFloat width = 1400, height = 1000;
    NSScreen *screen = NSScreen.mainScreen;
    if (screen) {
        NSRect available = [NSWindow contentRectForFrameRect:NSInsetRect(screen.visibleFrame, 16, 16)
                                                    styleMask:style];
        width = fmin(width, fmax(1010, NSWidth(available)));
        height = fmin(height, fmax(590, NSHeight(available)));
    }
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
        styleMask:style backing:NSBackingStoreBuffered defer:NO];
    _window.title = @"GreenCurve";
    _window.contentMinSize = NSMakeSize(1010, 590);
    [_window center];

    _sampleNames = [NSMutableDictionary dictionary];
    memcpy(_standardValues, concentrations, sizeof _standardValues);
    _standards = [self replicateField:3];
    _replicates = [self replicateField:2];
    _standardStepper = [self replicateStepper:@"Standard replicates"];
    _sampleStepper = [self replicateStepper:@"Sample replicates"];
    NSStackView *standardControl = [NSStackView stackViewWithViews:@[_standards, _standardStepper]];
    NSStackView *sampleControl = [NSStackView stackViewWithViews:@[_replicates, _sampleStepper]];
    standardControl.spacing = sampleControl.spacing = 3;

    NSButton *open = [NSButton buttonWithTitle:@"Open Workbook…" target:self action:@selector(openWorkbook:)];
    NSStackView *controls = [NSStackView stackViewWithViews:@[
        open, [NSTextField labelWithString:@"Standard replicates"], standardControl,
        [NSTextField labelWithString:@"Sample replicates"], sampleControl
    ]];
    controls.spacing = 12;

    _status = [NSTextField labelWithString:@"Choose a SparkControl workbook (.xlsx)."];
    _status.lineBreakMode = NSLineBreakByTruncatingMiddle;
    _status.textColor = NSColor.secondaryLabelColor;

    _plot = [Plot new];
    _plot.accessibilityLabel = @"Scatterplot of mean standard and sample fluorescence against DNA concentration";

    _table = [NSTableView new];
    _table.delegate = self;
    _table.dataSource = self;
    _table.rowHeight = 22;
    _table.usesAlternatingRowBackgroundColors = YES;
    _table.gridStyleMask = NSTableViewSolidVerticalGridLineMask;
    _table.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    _table.allowsColumnReordering = NO;
    _table.headerView = [[DilutionTableHeader alloc] initWithFrame:NSMakeRect(0, 0, 0, 42)];
    [self addColumn:@"name" title:@"Sample" width:90];
    [self addColumn:@"wells" title:@"Wells" width:72];
    [self addColumn:@"mass" title:@"ng/µL" width:62];
    [self addColumn:@"molarity" title:@"nM" width:62];
    for (int target = 1; target <= TARGETS; target++) {
        for (int v = 0; v < VOLUMES; v++) {
            int volume = finalVolumes[v];
            for (int part = 0; part < 2; part++) {
                NSString *label = part == 0 ? @"Sample stock" : @"Diluent";
                NSString *title = [NSString stringWithFormat:@"%d nM · %d µL final, %@ (µL)", target, volume, label];
                DilutionColumn *column = [[DilutionColumn alloc] initWithIdentifier:title];
                column.title = title;
                column.target = target;
                column.finalVolume = volume;
                column.stock = part == 0;
                column.width = 70;
                column.minWidth = 56;
                [_table addTableColumn:column];
            }
        }
    }
    [self addColumn:@"status" title:@"Status" width:132];
    NSScrollView *scroll = [NSScrollView new];
    scroll.borderType = NSBezelBorder;
    scroll.hasVerticalScroller = NO;
    scroll.hasHorizontalScroller = YES;
    scroll.documentView = _table;

    _csv = [NSButton buttonWithTitle:@"Save CSV…" target:self action:@selector(saveCSV:)];
    _pdf = [NSButton buttonWithTitle:@"Save PDF…" target:self action:@selector(savePDF:)];
    _csv.enabled = _pdf.enabled = NO;
    NSStackView *exports = [NSStackView stackViewWithViews:@[_csv, _pdf]];
    exports.spacing = 8;
    NSTextField *units = [NSTextField labelWithString:
        @"Stock and diluent volumes are in µL. A dash indicates stock below the target."];
    units.textColor = NSColor.secondaryLabelColor;

    NSView *plateView = [self buildPlateView];
    NSTextField *plateTitle = [NSTextField labelWithString:@"Plate Layout"];
    NSTextField *plotTitle = [NSTextField labelWithString:@"Scatterplot"];
    NSTextField *resultsTitle = [NSTextField labelWithString:@"Results"];
    for (NSTextField *title in @[plateTitle, plotTitle, resultsTitle])
        title.font = [NSFont systemFontOfSize:17 weight:NSFontWeightSemibold];

    NSScrollView *body = [NSScrollView new];
    body.borderType = NSNoBorder;
    body.hasVerticalScroller = YES;
    NSView *document = [ResultsDocumentView new];
    body.documentView = document;
    document.translatesAutoresizingMaskIntoConstraints = NO;
    NSView *content = _window.contentView;
    for (NSView *view in @[controls, _status, body]) {
        view.translatesAutoresizingMaskIntoConstraints = NO;
        [content addSubview:view];
    }
    for (NSView *view in @[plateTitle, plateView, plotTitle, _plot, resultsTitle, units, scroll, exports]) {
        view.translatesAutoresizingMaskIntoConstraints = NO;
        [document addSubview:view];
    }

    _tableHeight = [scroll.heightAnchor constraintEqualToConstant:64];
    [NSLayoutConstraint activateConstraints:@[
        [controls.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:18],
        [controls.topAnchor constraintEqualToAnchor:content.topAnchor constant:16],
        [_status.leadingAnchor constraintEqualToAnchor:controls.leadingAnchor],
        [_status.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-18],
        [_status.topAnchor constraintEqualToAnchor:controls.bottomAnchor constant:10],
        [body.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [body.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [body.topAnchor constraintEqualToAnchor:_status.bottomAnchor constant:8],
        [body.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [document.leadingAnchor constraintEqualToAnchor:body.contentView.leadingAnchor],
        [document.topAnchor constraintEqualToAnchor:body.contentView.topAnchor],
        [document.widthAnchor constraintEqualToAnchor:body.contentView.widthAnchor],
        [plateTitle.topAnchor constraintEqualToAnchor:document.topAnchor constant:8],
        [plateTitle.leadingAnchor constraintEqualToAnchor:document.leadingAnchor constant:18],
        [plateView.topAnchor constraintEqualToAnchor:plateTitle.bottomAnchor constant:8],
        [plateView.leadingAnchor constraintEqualToAnchor:plateTitle.leadingAnchor],
        [plotTitle.topAnchor constraintEqualToAnchor:plateTitle.topAnchor],
        [plotTitle.leadingAnchor constraintEqualToAnchor:_plot.leadingAnchor],
        [_plot.leadingAnchor constraintEqualToAnchor:plateView.trailingAnchor constant:22],
        [_plot.trailingAnchor constraintEqualToAnchor:document.trailingAnchor constant:-20],
        [_plot.topAnchor constraintEqualToAnchor:plateView.topAnchor],
        [_plot.bottomAnchor constraintEqualToAnchor:plateView.bottomAnchor],
        [resultsTitle.topAnchor constraintEqualToAnchor:plateView.bottomAnchor constant:22],
        [resultsTitle.leadingAnchor constraintEqualToAnchor:plateTitle.leadingAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:plateTitle.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:_plot.trailingAnchor],
        [units.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor],
        [units.topAnchor constraintEqualToAnchor:resultsTitle.bottomAnchor constant:8],
        [exports.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor],
        [exports.centerYAnchor constraintEqualToAnchor:units.centerYAnchor],
        [scroll.topAnchor constraintEqualToAnchor:units.bottomAnchor constant:6],
        [scroll.bottomAnchor constraintEqualToAnchor:document.bottomAnchor constant:-18],
        _tableHeight
    ]];
    [self useDefaultLayout];
    [self syncReplicateSteppers];
    [_window makeKeyAndOrderFront:nil];
    [NSApp activate];
}

- (NSView *)buildPlateView
{
    NSMutableArray<NSButton *> *buttons = [NSMutableArray arrayWithCapacity:WELLS];
    NSMutableArray<NSArray<NSView *> *> *rows = [NSMutableArray arrayWithCapacity:ROWS];
    for (int row = 0; row < ROWS; row++) {
        NSMutableArray<NSView *> *cells = [NSMutableArray arrayWithCapacity:COLS];
        for (int col = 0; col < COLS; col++) {
            NSButton *button = [NSButton new];
            button.title = @"";
            button.target = self;
            button.action = @selector(selectWell:);
            button.tag = row * COLS + col;
            button.bordered = NO;
            button.focusRingType = NSFocusRingTypeExterior;
            button.wantsLayer = YES;
            button.layer.cornerRadius = 7;
            [button.widthAnchor constraintEqualToConstant:43].active = YES;
            [button.heightAnchor constraintEqualToConstant:37].active = YES;
            [cells addObject:button];
            [buttons addObject:button];
        }
        [rows addObject:cells];
    }
    _wellButtons = [buttons copy];
    NSGridView *grid = [NSGridView gridViewWithViews:rows];
    grid.rowSpacing = 5;
    grid.columnSpacing = 5;

    NSTextField *legend = [NSTextField labelWithString:@""];
    NSMutableAttributedString *key = [[NSMutableAttributedString alloc] initWithString:@"●  Standards"
        attributes:@{NSForegroundColorAttributeName: NSColor.systemBlueColor}];
    [key appendAttributedString:[[NSAttributedString alloc] initWithString:@"      ●  Samples"
        attributes:@{NSForegroundColorAttributeName: NSColor.systemTealColor}]];
    legend.attributedStringValue = key;

    _groupStatus = [NSTextField labelWithString:@""];
    _groupStatus.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    _groupStatus.lineBreakMode = NSLineBreakByTruncatingTail;
    _valueLabel = [NSTextField labelWithString:@""];
    _groupValue = [NSTextField textFieldWithString:@""];
    _groupValue.delegate = self;
    _plateMessage = [NSTextField wrappingLabelWithString:@""];
    _plateMessage.textColor = NSColor.secondaryLabelColor;
    _plateMessage.maximumNumberOfLines = 5;
    NSStackView *editor = [NSStackView stackViewWithViews:@[_groupStatus, _valueLabel, _groupValue]];
    editor.spacing = 10;
    [_groupValue.widthAnchor constraintEqualToConstant:200].active = YES;

    NSView *view = [NSView new];
    for (NSView *child in @[grid, editor, legend, _plateMessage]) {
        child.translatesAutoresizingMaskIntoConstraints = NO;
        [view addSubview:child];
    }
    [NSLayoutConstraint activateConstraints:@[
        [grid.leadingAnchor constraintEqualToAnchor:view.leadingAnchor],
        [grid.trailingAnchor constraintEqualToAnchor:view.trailingAnchor],
        [grid.topAnchor constraintEqualToAnchor:view.topAnchor],
        [legend.leadingAnchor constraintEqualToAnchor:grid.leadingAnchor],
        [legend.topAnchor constraintEqualToAnchor:grid.bottomAnchor constant:8],
        [editor.leadingAnchor constraintEqualToAnchor:grid.leadingAnchor],
        [editor.topAnchor constraintEqualToAnchor:legend.bottomAnchor constant:8],
        [_plateMessage.leadingAnchor constraintEqualToAnchor:grid.leadingAnchor],
        [_plateMessage.trailingAnchor constraintEqualToAnchor:grid.trailingAnchor],
        [_plateMessage.topAnchor constraintEqualToAnchor:editor.bottomAnchor constant:4],
        [_plateMessage.bottomAnchor constraintEqualToAnchor:view.bottomAnchor]
    ]];
    return view;
}

- (void)useDefaultLayout
{
    _layoutStandards = [self replicateCount:_standards];
    _layoutReplicates = [self replicateCount:_replicates];
    defaultLayout(&_layout, _layoutStandards, _layoutReplicates);
    for (int i = 0; i < _layout.standardCount; i++)
        _layout.standards[i].concentration = _standardValues[i];
    [self updateNames];
    _activeGroup = -1;
    [self showGroupEditor];
    [self renderPlate];
}

- (void)updateNames
{
    NSMutableArray<NSString *> *names = [NSMutableArray arrayWithCapacity:_layout.sampleCount];
    for (int i = 0; i < _layout.sampleCount; i++)
        [names addObject:_sampleNames[wellNames(&_layout.samples[i])] ?: @""];
    _names = [names copy];
}

- (void)showGroupEditor
{
    BOOL active = _activeGroup >= 0;
    _groupValue.enabled = active;
    _valueLabel.stringValue = active ? (_activeStandard ? @"Concentration (ng/µL)" : @"Sample name") : @"";
    _groupValue.accessibilityLabel = _valueLabel.stringValue;
    _groupValue.placeholderString = active ? (_activeStandard ? @"e.g. 10" : @"e.g. Library 01") : @"";
    _plateMessage.stringValue = active ? @"Press Return or click away to save the edit." :
        @"Click a blue well to edit its concentration or a teal well to name its sample.";
    if (!active) {
        _groupStatus.stringValue = @"Plate groups";
        _groupValue.stringValue = @"";
        return;
    }
    if (_activeStandard) {
        Group *group = &_layout.standards[_activeGroup];
        _groupStatus.stringValue = wellNames(group);
        _groupValue.stringValue = [NSString stringWithFormat:@"%.15g", group->concentration];
    } else {
        _groupStatus.stringValue = wellNames(&_layout.samples[_activeGroup]);
        _groupValue.stringValue = _names[_activeGroup];
    }
}

- (void)selectWell:(NSButton *)button
{
    [_window makeFirstResponder:nil];
    int well = (int)button.tag;
    _activeGroup = -1;
    for (int i = 0; i < _layout.standardCount; i++) {
        Group *group = &_layout.standards[i];
        for (int j = 0; j < group->count; j++) {
            if (group->wells[j] == well) {
                _activeGroup = i;
                _activeStandard = YES;
            }
        }
    }
    for (int i = 0; i < _layout.sampleCount; i++) {
        Group *group = &_layout.samples[i];
        for (int j = 0; j < group->count; j++) {
            if (group->wells[j] == well) {
                _activeGroup = i;
                _activeStandard = NO;
            }
        }
    }
    [self showGroupEditor];
    [self renderPlate];
    if (_activeGroup >= 0)
        [_groupValue selectText:nil];
}

- (void)controlTextDidChange:(NSNotification *)notification
{
    if (notification.object == _standards || notification.object == _replicates)
        [self syncReplicateSteppers];
}

- (void)controlTextDidEndEditing:(NSNotification *)notification
{
    if (notification.object == _groupValue)
        [self commitGroupValue];
    else
        [self updateReplicateCounts];
}

- (void)updateReplicateCounts
{
    if ([self replicateCount:_standards] != _layoutStandards ||
        [self replicateCount:_replicates] != _layoutReplicates) {
        [self useDefaultLayout];
        [self recalculate];
    }
    [self syncReplicateSteppers];
}

- (void)commitGroupValue
{
    if (_activeGroup < 0)
        return;
    NSString *value = [_groupValue.stringValue stringByTrimmingCharactersInSet:
        NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (_activeStandard) {
        NSScanner *scanner = [NSScanner scannerWithString:value];
        double concentration;
        if (![scanner scanDouble:&concentration] || !scanner.isAtEnd ||
            !isfinite(concentration) || concentration < 0) {
            [self showGroupEditor];
            _plateMessage.stringValue = @"Enter a numeric concentration of 0 ng/µL or more.";
            return;
        }
        if (concentration == _standardValues[_activeGroup])
            return;
        _standardValues[_activeGroup] = concentration;
        _layout.standards[_activeGroup].concentration = concentration;
    } else {
        if ([value isEqualToString:_names[_activeGroup]])
            return;
        _sampleNames[wellNames(&_layout.samples[_activeGroup])] = value;
        [self updateNames];
    }
    [self showGroupEditor];
    [self renderPlate];
    [self recalculate];
}

- (void)renderPlate
{
    int owners[WELLS] = {0};
    int replicate[WELLS] = {0};
    for (int i = 0; i < _layout.standardCount; i++) {
        Group *group = &_layout.standards[i];
        for (int j = 0; j < group->count; j++) {
            owners[group->wells[j]] = i + 1;
            replicate[group->wells[j]] = j + 1;
        }
    }
    for (int i = 0; i < _layout.sampleCount; i++) {
        Group *group = &_layout.samples[i];
        for (int j = 0; j < group->count; j++) {
            owners[group->wells[j]] = -i - 1;
            replicate[group->wells[j]] = j + 1;
        }
    }

    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
    paragraph.alignment = NSTextAlignmentCenter;
    paragraph.lineBreakMode = NSLineBreakByTruncatingTail;
    for (NSButton *button in _wellButtons) {
        int owner = owners[button.tag];
        BOOL selected = _activeGroup >= 0 &&
            owner == (_activeStandard ? _activeGroup + 1 : -_activeGroup - 1);
        NSColor *tint = owner > 0 ? NSColor.systemBlueColor : owner < 0 ? NSColor.systemTealColor : NSColor.secondaryLabelColor;
        NSString *address = wellName((int)button.tag);
        NSString *value = @"";
        NSString *details = address;
        if (owner > 0) {
            value = [NSString stringWithFormat:@"%.5g", _layout.standards[owner - 1].concentration];
            details = [NSString stringWithFormat:@"%@, standard %@ ng/µL, replicate %d of %d",
                       address, value, replicate[button.tag], _layoutStandards];
        } else if (owner < 0) {
            value = _names[-owner - 1];
            NSString *sample = value.length ? value : @"Sample";
            details = [NSString stringWithFormat:@"%@, %@, replicate %d of %d", address, sample,
                       replicate[button.tag], _layoutReplicates];
        }
        int row = (int)button.tag / COLS;
        int block = owner < 0 ? (-owner - 1) / ROWS : 0;
        CGFloat fill = owner ? ((row + block) % 2 ? 0.19 : 0.11) : 0.06;
        button.layer.backgroundColor = [tint colorWithAlphaComponent:selected ? 0.31 : fill].CGColor;
        button.layer.borderColor = [tint colorWithAlphaComponent:selected ? 1.0 : 0.32].CGColor;
        button.layer.borderWidth = selected ? 2 : 1;
        button.toolTip = details;
        button.accessibilityLabel = details;
        NSDictionary *attributes = @{
            NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightSemibold],
            NSForegroundColorAttributeName: NSColor.labelColor,
            NSParagraphStyleAttributeName: paragraph
        };
        NSMutableAttributedString *title = [[NSMutableAttributedString alloc] initWithString:address attributes:attributes];
        if (value.length) {
            [title appendAttributedString:[[NSAttributedString alloc]
                initWithString:[@"\n" stringByAppendingString:value] attributes:@{
                    NSFontAttributeName: [NSFont systemFontOfSize:9],
                    NSForegroundColorAttributeName: NSColor.labelColor,
                    NSParagraphStyleAttributeName: paragraph
                }]];
        }
        button.attributedTitle = title;
    }
}


- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    (void)sender;
    return YES;
}

- (NSTextField *)replicateField:(int)number
{
    NSTextField *field = [NSTextField textFieldWithString:[NSString stringWithFormat:@"%d", number]];
    field.alignment = NSTextAlignmentCenter;
    field.delegate = self;
    field.accessibilityLabel = number == 3 ? @"Standard replicates" : @"Sample replicates";
    [field.widthAnchor constraintEqualToConstant:42].active = YES;
    return field;
}

- (NSStepper *)replicateStepper:(NSString *)label
{
    NSStepper *stepper = [NSStepper new];
    stepper.minValue = 1;
    stepper.increment = 1;
    stepper.valueWraps = NO;
    stepper.target = self;
    stepper.action = @selector(stepReplicateCount:);
    stepper.accessibilityLabel = label;
    return stepper;
}

- (void)syncReplicateSteppers
{
    int standards = [self replicateCount:_standards];
    int samples = [self replicateCount:_replicates];
    _standardStepper.maxValue = COLS - MAX(1, samples);
    _sampleStepper.maxValue = COLS - MAX(1, standards);
    _standardStepper.integerValue = MAX(1, MIN(standards, (int)_standardStepper.maxValue));
    _sampleStepper.integerValue = MAX(1, MIN(samples, (int)_sampleStepper.maxValue));
}

- (void)stepReplicateCount:(NSStepper *)stepper
{
    // Ending text editing can synchronize the steppers before this click is committed.
    NSInteger value = stepper.integerValue;
    [_window makeFirstResponder:nil];
    NSTextField *field = stepper == _standardStepper ? _standards : _replicates;
    field.integerValue = value;
    [self updateReplicateCounts];
}

- (void)addColumn:(NSString *)identifier title:(NSString *)title width:(CGFloat)width
{
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:identifier];
    column.title = title;
    column.width = width;
    column.minWidth = width * 0.85;
    [_table addTableColumn:column];
}

- (void)openWorkbook:(id)sender
{
    (void)sender;
    [_window makeFirstResponder:nil];
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.allowedContentTypes = @[[UTType typeWithFilenameExtension:@"xlsx"]];
    [panel beginSheetModalForWindow:_window completionHandler:^(NSModalResponse response) {
        if (response != NSModalResponseOK)
            return;
        [self loadWorkbook:panel.URL];
    }];
}

- (void)loadWorkbook:(NSURL *)url
{
    Well plate[ROWS][COLS] = {0};
    NSString *error = readWorkbook(url, plate);
    if (error) {
        [self showError:error];
        return;
    }
    memcpy(_plate, plate, sizeof plate);
    if (![_source isEqual:url])
        _reportURL = nil;
    _source = url;
    [self recalculate];
}

- (int)replicateCount:(NSTextField *)field
{
    NSString *valueText = field.currentEditor.string ?: field.stringValue;
    NSScanner *scanner = [NSScanner scannerWithString:
        [valueText stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]];
    NSInteger value;
    return [scanner scanInteger:&value] && scanner.isAtEnd && value >= 1 && value < COLS ? (int)value : 0;
}

- (void)recalculate
{
    if (!_source)
        return;
    char error[160] = "Enter positive replicate counts that fit within the 12 plate columns.";
    _ready = _layout.standardCount &&
        analyze(_plate, &_layout, _layoutStandards, _layoutReplicates, &_result, error, sizeof error);
    _csv.enabled = _pdf.enabled = _ready;
    _plot.ready = _ready;
    _plot.assay = _result;
    _plot.needsDisplay = YES;
    [_table reloadData];
    NSInteger rows = _ready ? _result.count + _result.missing : 0;
    _tableHeight.constant = fmax(64, NSHeight(_table.headerView.frame) +
                                      rows * (_table.rowHeight + _table.intercellSpacing.height) + 2);
    if (!_ready) {
        _status.stringValue = [NSString stringWithUTF8String:error];
        _status.toolTip = nil;
        return;
    }
    NSString *counts = [NSString stringWithFormat:@"%d complete samples", _result.count];
    if (_result.missing)
        counts = [counts stringByAppendingFormat:@" · %d incomplete groups", _result.missing];
    NSError *saveError = [self saveAutomaticReport];
    _status.stringValue = saveError ?
        [NSString stringWithFormat:@"%@   ·   Could not save PDF: %@", counts, saveError.localizedDescription] :
        [NSString stringWithFormat:@"%@   ·   Saved %@", counts, _reportURL.lastPathComponent];
    _status.toolTip = saveError ? saveError.localizedDescription : _reportURL.path;
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    (void)tableView;
    return _ready ? _result.count + _result.missing : 0;
}

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    NSString *key = column.identifier;
    NSTextField *cell = [tableView makeViewWithIdentifier:key owner:self];
    if (!cell) {
        cell = [NSTextField labelWithString:@""];
        cell.identifier = key;
        cell.lineBreakMode = NSLineBreakByTruncatingTail;
        cell.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
    }
    BOOL incomplete = row >= _result.count;
    Sample sample = incomplete ? _result.incomplete[row - _result.count] : _result.samples[row];
    NSString *value = @"";
    if ([key isEqualToString:@"name"]) {
        value = _names[sample.group];
    } else if ([key isEqualToString:@"wells"]) {
        value = wellNames(&_layout.samples[sample.group]);
    } else if ([key isEqualToString:@"status"]) {
        value = incomplete ? @"Incomplete" : sampleStatus(sample);
    } else if (!incomplete) {
        if ([key isEqualToString:@"mass"]) {
            value = [NSString stringWithFormat:@"%.3f", sample.mass];
        } else if ([key isEqualToString:@"molarity"]) {
            value = [NSString stringWithFormat:@"%.3f", sample.molarity];
        } else {
            DilutionColumn *part = (DilutionColumn *)column;
            double stock, diluent;
            if (dilution(sample, part.target, part.finalVolume, &stock, &diluent))
                value = [NSString stringWithFormat:@"%.1f", part.stock ? stock : diluent];
            else
                value = @"—";
        }
    }
    BOOL isDilution = [column isKindOfClass:DilutionColumn.class];
    cell.alignment = isDilution ? NSTextAlignmentCenter : NSTextAlignmentLeft;
    cell.stringValue = value;
    cell.toolTip = isDilution && [value isEqualToString:@"—"] ? @"Stock below the target concentration" :
                   value.length ? value : nil;
    cell.textColor = [key isEqualToString:@"status"] && value.length ?
                     NSColor.systemOrangeColor : NSColor.labelColor;
    return cell;
}

- (void)showError:(NSString *)message
{
    NSAlert *alert = [NSAlert new];
    alert.messageText = message;
    [alert beginSheetModalForWindow:_window completionHandler:nil];
}

- (NSData *)reportData
{
    return reportPDF(_source.lastPathComponent, &_layout, &_result, _names);
}

- (NSError *)saveAutomaticReport
{
    NSData *data = [self reportData];
    if (!data)
        return [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError
            userInfo:@{NSLocalizedDescriptionKey: @"Could not create the PDF report."}];

    NSError *error = nil;
    if (_reportURL) {
        [data writeToURL:_reportURL options:NSDataWritingAtomic error:&error];
        return error;
    }

    NSURL *folder = _source.URLByDeletingLastPathComponent;
    NSString *stem = _source.lastPathComponent.stringByDeletingPathExtension;
    for (NSUInteger copy = 1; ; copy++) {
        NSString *name = copy == 1 ? [stem stringByAppendingString:@"_report.pdf"] :
            [NSString stringWithFormat:@"%@_report %lu.pdf", stem, (unsigned long)copy];
        NSURL *url = [folder URLByAppendingPathComponent:name];
        if ([data writeToURL:url options:NSDataWritingWithoutOverwriting error:&error]) {
            _reportURL = url;
            return nil;
        }
        if (![error.domain isEqualToString:NSCocoaErrorDomain] || error.code != NSFileWriteFileExistsError)
            return error;
    }
}

- (void)saveData:(NSData *)data suffix:(NSString *)suffix type:(UTType *)type
{
    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.allowedContentTypes = @[type];
    panel.nameFieldStringValue = [_source.lastPathComponent.stringByDeletingPathExtension stringByAppendingString:suffix];
    panel.directoryURL = _source.URLByDeletingLastPathComponent;
    [panel beginSheetModalForWindow:_window completionHandler:^(NSModalResponse response) {
        if (response != NSModalResponseOK)
            return;
        NSError *error;
        if (![data writeToURL:panel.URL options:NSDataWritingAtomic error:&error])
            [self showError:error.localizedDescription];
    }];
}

- (void)saveCSV:(id)sender
{
    (void)sender;
    NSMutableString *csv = [NSMutableString stringWithString:@"Sample,Wells,Mean RFU,DNA ng/uL,DNA nM"];
    for (int t = 1; t <= TARGETS; t++) {
        for (int v = 0; v < VOLUMES; v++) {
            [csv appendFormat:@",%d nM %d uL stock (uL),%d nM %d uL diluent (uL)",
             t, finalVolumes[v], t, finalVolumes[v]];
        }
    }
    [csv appendString:@",Status\n"];
    for (int i = 0; i < _result.count; i++) {
        Sample sample = _result.samples[i];
        [csv appendFormat:@"%@,%@,%.8g,%.8g,%.8g", csvField(_names[sample.group]),
            csvField(wellNames(&_layout.samples[sample.group])), sample.reading, sample.mass, sample.molarity];
        for (int t = 1; t <= TARGETS; t++) {
            for (int v = 0; v < VOLUMES; v++) {
                double stock, diluent;
                if (dilution(sample, t, finalVolumes[v], &stock, &diluent))
                    [csv appendFormat:@",%.1f,%.1f", stock, diluent];
                else
                    [csv appendString:@",Stock too low,"];
            }
        }
        [csv appendFormat:@",%@\n", sampleStatus(sample)];
    }
    for (int i = 0; i < _result.missing; i++) {
        int group = _result.incomplete[i].group;
        [csv appendFormat:@"%@,%@", csvField(_names[group]), csvField(wellNames(&_layout.samples[group]))];
        for (int col = 0; col < 3 + TARGETS * VOLUMES * 2; col++)
            [csv appendString:@","];
        [csv appendString:@",Incomplete\n"];
    }
    [self saveData:[csv dataUsingEncoding:NSUTF8StringEncoding] suffix:@"_dilutions.csv"
              type:[UTType typeWithFilenameExtension:@"csv"]];
}

- (void)savePDF:(id)sender
{
    (void)sender;
    NSData *data = [self reportData];
    if (data)
        [self saveData:data suffix:@"_report.pdf" type:UTTypePDF];
    else
        [self showError:@"Could not create the PDF report."];
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        App *app = [App new];
        NSApp.delegate = app;
        [NSApp run];
    }
    return 0;
}
