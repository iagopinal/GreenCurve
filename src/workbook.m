#import "workbook.h"

#include <math.h>

static NSXMLDocument *workbookXML(NSURL *url, NSString *entry)
{
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/unzip"];
    task.arguments = @[@"-p", url.path, entry];
    NSPipe *pipe = [NSPipe pipe];
    task.standardOutput = pipe;
    task.standardError = [NSFileHandle fileHandleWithNullDevice];
    if (![task launchAndReturnError:NULL])
        return nil;

    NSMutableData *data = [NSMutableData data];
    for (;;) {
        NSData *chunk = [pipe.fileHandleForReading readDataOfLength:65536];
        if (!chunk.length)
            break;
        if (data.length + chunk.length > 16 * 1024 * 1024) {
            if (task.running)
                [task terminate];
            [pipe.fileHandleForReading closeFile];
            [task waitUntilExit];
            return nil;
        }
        [data appendData:chunk];
    }
    [task waitUntilExit];
    if (task.terminationStatus || !data.length)
        return nil;
    return [[NSXMLDocument alloc] initWithData:data options:NSXMLNodeLoadExternalEntitiesNever error:NULL];
}

static NSString *attr(NSXMLElement *node, NSString *name)
{
    return [node attributeForName:name].stringValue;
}

static NSArray<NSXMLElement *> *nodes(NSXMLNode *node, NSString *path)
{
    return (NSArray<NSXMLElement *> *)[node nodesForXPath:path error:NULL];
}

static NSString *trim(NSString *value)
{
    return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSString *richText(NSXMLElement *node)
{
    NSMutableString *value = [NSMutableString string];
    for (NSXMLElement *text in nodes(node, @"./*[local-name()='t'] | ./*[local-name()='r']/*[local-name()='t']"))
        [value appendString:text.stringValue ?: @""];
    return trim(value);
}

NSString *readWorkbook(NSURL *url, Well plate[ROWS][COLS])
{
    NSXMLDocument *book = workbookXML(url, @"xl/workbook.xml");
    if (!book)
        return @"Could not read the Excel workbook. Choose a readable .xlsx file.";

    NSXMLElement *sheet = nodes(book, @"//*[local-name()='sheet' and @name='Result sheet']").firstObject;
    if (!sheet)
        return @"The workbook must contain the SparkControl “Result sheet” tab.";

    NSString *identifier = nil;
    for (NSXMLNode *attribute in sheet.attributes) {
        if ([attribute.localName isEqualToString:@"id"])
            identifier = attribute.stringValue;
    }
    NSXMLDocument *relations = workbookXML(url, @"xl/_rels/workbook.xml.rels");
    NSString *entry = nil;
    for (NSXMLElement *link in nodes(relations, @"//*[local-name()='Relationship']")) {
        if ([attr(link, @"Id") isEqualToString:identifier]) {
            NSString *target = attr(link, @"Target");
            entry = [target hasPrefix:@"/"] ? [target substringFromIndex:1] :
                    [@"xl/" stringByAppendingString:target ?: @""];
            break;
        }
    }
    if ([entry rangeOfString:@"^xl/worksheets/[A-Za-z0-9_.-]+\\.xml$"
                     options:NSRegularExpressionSearch].location != 0 || !entry.length)
        return @"Could not locate the worksheet data.";

    NSXMLDocument *worksheet = workbookXML(url, entry);
    if (!worksheet)
        return @"Could not read the worksheet data.";

    NSMutableArray<NSString *> *strings = [NSMutableArray array];
    NSXMLDocument *shared = workbookXML(url, @"xl/sharedStrings.xml");
    for (NSXMLElement *item in nodes(shared, @"//*[local-name()='si']"))
        [strings addObject:richText(item)];

    NSMutableDictionary<NSString *, NSString *> *cells = [NSMutableDictionary dictionary];
    NSArray<NSXMLElement *> *rows = nodes(worksheet, @"//*[local-name()='sheetData']/*[local-name()='row']");
    for (NSXMLElement *row in rows) {
        for (NSXMLElement *cell in nodes(row, @"./*[local-name()='c']")) {
            NSString *address = attr(cell, @"r");
            if (!address.length)
                continue;
            NSString *type = attr(cell, @"t");
            NSString *value = trim(nodes(cell, @"./*[local-name()='v']").firstObject.stringValue);
            if ([type isEqualToString:@"s"]) {
                NSScanner *scanner = [NSScanner scannerWithString:value ?: @""];
                NSInteger index;
                value = [scanner scanInteger:&index] && scanner.isAtEnd &&
                        index >= 0 && (NSUInteger)index < strings.count ? strings[index] : @"#INVALID";
            } else if ([type isEqualToString:@"inlineStr"]) {
                value = richText(nodes(cell, @"./*[local-name()='is']").firstObject);
            } else if ([type isEqualToString:@"b"] || [type isEqualToString:@"e"] ||
                       (!value.length && nodes(cell, @"./*[local-name()='f']").count)) {
                value = @"#INVALID";
            }
            if (value.length)
                cells[address] = value;
        }
    }

    NSInteger header = 0;
    for (NSXMLElement *row in rows) {
        NSInteger number = attr(row, @"r").integerValue;
        if (number < 1 || number > 1048568)
            continue;
        if (![cells[[NSString stringWithFormat:@"A%ld", (long)number]] isEqualToString:@"<>"])
            continue;
        BOOL matches = YES;
        for (int col = 0; col < COLS; col++) {
            NSString *address = [NSString stringWithFormat:@"%c%ld", 'B' + col, (long)number];
            matches &= [cells[address] isEqualToString:[NSString stringWithFormat:@"%d", col + 1]];
        }
        if (matches && header)
            return @"Multiple plate tables were found. Use a workbook with one measurement.";
        if (matches)
            header = number;
    }
    if (!header)
        return @"Could not find the SparkControl 96-well plate table.";

    for (int row = 0; row < ROWS; row++) {
        long number = (long)header + 1 + row;
        if (![cells[[NSString stringWithFormat:@"A%ld", number]] isEqualToString:
              [NSString stringWithFormat:@"%c", 'A' + row]])
            return @"The plate rows must be labeled A through H.";
        for (int col = 0; col < COLS; col++) {
            NSString *value = cells[[NSString stringWithFormat:@"%c%ld", 'B' + col, number]];
            if (!value.length)
                continue;
            NSScanner *scanner = [NSScanner scannerWithString:value];
            double reading;
            if ([scanner scanDouble:&reading] && scanner.isAtEnd && isfinite(reading))
                plate[row][col] = (Well){reading, READING};
            else
                plate[row][col].kind = INVALID;
        }
    }
    return nil;
}
