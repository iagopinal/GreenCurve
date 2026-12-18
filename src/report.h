#import <Cocoa/Cocoa.h>
#include "assay.h"

@interface Plot : NSView
@property Assay assay;
@property BOOL ready;
@end

NSString *wellName(int well);
NSString *wellNames(const Group *group);
NSString *sampleStatus(Sample sample);
NSData *reportPDF(NSString *source, const Layout *layout, const Assay *assay, NSArray<NSString *> *names);
