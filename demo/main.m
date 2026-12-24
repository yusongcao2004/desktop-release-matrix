#import <Cocoa/Cocoa.h>

static id Fail(NSString **problem, NSString *message) {
    *problem = message;
    return nil;
}

static NSStringEncoding JSONEncoding(NSData *data) {
    // An object starts with ASCII whitespace or '{', optionally after a BOM.
    const unsigned char *b = data.bytes;
    if (data.length >= 4) {
        if (!b[0] && !b[1]) return NSUTF32BigEndianStringEncoding;
        if (!b[2] && !b[3]) return NSUTF32LittleEndianStringEncoding;
        if (!b[0] || (b[0] == 0xfe && b[1] == 0xff)) return NSUTF16BigEndianStringEncoding;
        if (!b[1] || (b[0] == 0xff && b[1] == 0xfe)) return NSUTF16LittleEndianStringEncoding;
    }
    return NSUTF8StringEncoding;
}

// Foundation can strip a leading U+FEFF from a string and coalesce repeated keys.
// Prefix each string with its offset so the decoder preserves both. It still
// validates the JSON syntax and decodes all string escapes.
static NSData *ProtectStrings(NSData *data) {
    NSStringEncoding encoding = JSONEncoding(data);
    NSData *quote = [@"\"" dataUsingEncoding:encoding];
    NSData *slash = [@"\\" dataUsingEncoding:encoding];
    NSUInteger width = quote.length;
    if (data.length % width) return nil;
    const unsigned char *bytes = data.bytes;
    NSMutableData *guarded = [NSMutableData data];
    NSUInteger start = 0;
    // Foundation can mistake a UTF-32LE BOM for UTF-16LE. A leading JSON space
    // signals the byte order without changing any input string.
    if (encoding == NSUTF32LittleEndianStringEncoding && !memcmp(bytes, "\xff\xfe\0\0", 4)) {
        [guarded appendData:[@" " dataUsingEncoding:encoding]];
        start = width;
    }
    BOOL inString = NO;
    for (NSUInteger i = start; i + width <= data.length; i += width) {
        if (inString && memcmp(bytes + i, slash.bytes, width) == 0) { i += width; continue; }
        if (memcmp(bytes + i, quote.bytes, width) != 0) continue;
        inString = !inString;
        if (inString) {
            [guarded appendBytes:bytes + start length:i + width - start];
            NSString *prefix = [NSString stringWithFormat:@"%lu:", (unsigned long)i];
            [guarded appendData:[prefix dataUsingEncoding:encoding]];
            start = i + width;
        }
    }
    if (!start) return data;
    [guarded appendBytes:bytes + start length:data.length - start];
    return guarded;
}

static id RestoreStrings(id value, NSString **problem) {
    if ([value isKindOfClass:NSString.class]) {
        NSRange colon = [value rangeOfString:@":" options:NSLiteralSearch];
        if (colon.location == NSNotFound) return Fail(problem, @"invalid JSON string");
        return [value substringFromIndex:NSMaxRange(colon)];
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *object = [NSMutableDictionary dictionary];
        for (NSString *key in value) {
            NSString *name = RestoreStrings(key, problem);
            if (!name) return nil;
            if (object[name]) return Fail(problem, @"duplicate JSON field");
            id item = RestoreStrings(value[key], problem);
            if (!item) return nil;
            object[name] = item;
        }
        return object;
    }
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *array = [NSMutableArray array];
        for (id item in value) {
            id restored = RestoreStrings(item, problem);
            if (!restored) return nil;
            [array addObject:restored];
        }
        return array;
    }
    return value;
}

static NSDictionary *ReadObject(NSURL *url, NSString **problem) {
    NSData *data = url ? [NSData dataWithContentsOfURL:url] : nil;
    if (!data) return Fail(problem, @"cannot read file");
    NSData *guarded = ProtectStrings(data);
    id object = guarded ? [NSJSONSerialization JSONObjectWithData:guarded options:0 error:NULL] : nil;
    if (![object isKindOfClass:NSDictionary.class])
        return Fail(problem, @"expected a JSON object");
    return RestoreStrings(object, problem);
}

static NSDictionary *Document(NSString *text) {
    return @{@"version": @2, @"document": @{@"text": text}};
}

// Normalize in memory. Loading a document never writes to the source file.
static NSDictionary *ReadDocument(NSURL *url, NSString **problem) {
    NSDictionary *source = ReadObject(url, problem);
    if (!source) return nil;
    NSNumber *version = source[@"version"];
    if (![version isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)version) == CFBooleanGetTypeID() ||
        CFNumberIsFloatType((__bridge CFNumberRef)version))
        return Fail(problem, @"invalid document version");
    if ([version isEqual:@1]) {
        NSString *text = source[@"text"];
        if (source.count != 2 || ![text isKindOfClass:NSString.class])
            return Fail(problem, @"invalid v1 document: expected a text string and only version and text fields");
        return Document(text);
    }
    if (![version isEqual:@2]) return Fail(problem, @"unsupported document version");
    NSDictionary *body = source[@"document"];
    if (source.count != 2 || ![body isKindOfClass:NSDictionary.class] ||
        body.count != 1 || ![body[@"text"] isKindOfClass:NSString.class])
        return Fail(problem, @"invalid v2 document: expected document with a single text string");
    return source;
}

static NSString *SaveDocument(NSDictionary *document, NSURL *destination, NSString **problem) {
    if (!destination) return @"save cancelled";
    NSData *data = [NSJSONSerialization dataWithJSONObject:document
        options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:NULL];
    if (![data writeToURL:destination options:NSDataWritingAtomic error:NULL])
        return Fail(problem, @"could not write document");
    return @"saved";
}

static BOOL IsColor(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] != 7) return NO;
    return [value rangeOfString:@"^#[0-9A-Fa-f]{6}$"
                        options:NSRegularExpressionSearch].length == 7;
}

static NSDictionary *ReadTheme(NSString **problem) {
    NSURL *url = [NSBundle.mainBundle URLForResource:@"theme" withExtension:@"json"];
    NSDictionary *theme = ReadObject(url, problem);
    if (!theme) return nil;
    if (![theme[@"name"] isKindOfClass:NSString.class] || ![theme[@"name"] length] ||
        !IsColor(theme[@"background"]) || !IsColor(theme[@"foreground"]))
        return Fail(problem, @"invalid theme: expected a name and two hex colors");
    return theme;
}

static NSColor *Color(NSString *hex) {
    unsigned long rgb = strtoul(hex.UTF8String + 1, NULL, 16);
    return [NSColor colorWithSRGBRed:((rgb >> 16) & 255) / 255.0
        green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

@interface Editor : NSObject <NSWindowDelegate, NSTextViewDelegate, NSApplicationDelegate>
@property(strong) NSWindow *window;
@property(strong) NSTextView *textView;
@property(strong) NSURL *file;
@end

@implementation Editor
- (void)showProblem:(NSString *)message {
    NSAlert *alert = [NSAlert new];
    alert.messageText = message;
    [alert runModal];
}

- (BOOL)mayDiscard {
    if (!self.window.documentEdited) return YES;
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"Discard the unsaved edits?";
    [alert addButtonWithTitle:@"Keep editing"];
    [alert addButtonWithTitle:@"Discard"];
    return [alert runModal] == NSAlertSecondButtonReturn;
}

- (void)openFile:(id)sender {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    if ([panel runModal] != NSModalResponseOK) return;
    NSString *problem = nil;
    NSDictionary *document = ReadDocument(panel.URL, &problem);
    if (!document) { [self showProblem:problem]; return; }
    if (![self mayDiscard]) return;
    self.textView.string = document[@"document"][@"text"];
    [self.textView.undoManager removeAllActions];
    self.file = panel.URL;
    self.window.documentEdited = NO;
}

- (void)saveFile:(id)sender {
    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.nameFieldStringValue = self.file.lastPathComponent ?: @"note.json";
    if (self.file) panel.directoryURL = self.file.URLByDeletingLastPathComponent;
    NSURL *destination = [panel runModal] == NSModalResponseOK ? panel.URL : nil;
    NSString *problem = nil;
    if (!SaveDocument(Document(self.textView.string), destination, &problem)) {
        [self showProblem:problem];
    } else if (destination) {
        self.file = destination;
        self.window.documentEdited = NO;
    }
}

- (void)textDidChange:(NSNotification *)note { self.window.documentEdited = YES; }

- (BOOL)windowShouldClose:(NSWindow *)window {
    if (![self mayDiscard]) return NO;
    window.documentEdited = NO;
    return YES;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app { return YES; }

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
    return [self mayDiscard] ? NSTerminateNow : NSTerminateCancel;
}

- (void)showWindowWithTheme:(NSDictionary *)theme document:(NSDictionary *)document {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 480, 300)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
        backing:NSBackingStoreBuffered defer:NO];
    self.window.releasedWhenClosed = NO;
    self.window.minSize = NSMakeSize(260, 160);
    self.window.title = [@"Release Notes / " stringByAppendingString:theme[@"name"]];
    self.window.delegate = self;
    NSView *content = self.window.contentView;
    NSButton *open = [NSButton buttonWithTitle:@"Open..." target:self action:@selector(openFile:)];
    NSButton *save = [NSButton buttonWithTitle:@"Save As..." target:self action:@selector(saveFile:)];
    NSStackView *buttons = [NSStackView stackViewWithViews:@[open, save]];
    buttons.frame = NSMakeRect(8, 262, 175, 30);
    buttons.autoresizingMask = NSViewMinYMargin;
    [content addSubview:buttons];
    NSScrollView *scroll = [NSTextView scrollableTextView];
    scroll.frame = NSMakeRect(8, 8, 464, 248);
    scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [content addSubview:scroll];
    self.textView = (NSTextView *)scroll.documentView;
    self.textView.richText = NO;
    self.textView.allowsUndo = YES;
    self.textView.backgroundColor = Color(theme[@"background"]);
    self.textView.textColor = Color(theme[@"foreground"]);
    self.textView.insertionPointColor = self.textView.textColor;
    self.textView.string = document[@"document"][@"text"];
    self.textView.delegate = self;
    [self.window center];
    [self.window makeKeyAndOrderFront:nil];
}
@end

static int PrintError(NSString *problem) {
    fprintf(stderr, "%s\n", problem.UTF8String);
    return 1;
}

static NSURL *FileURL(const char *argument) {
    if (!*argument || ![NSString stringWithUTF8String:argument]) return nil;
    // Keep the original bytes, including a leading UTF-8 BOM in a filename.
    return [NSURL fileURLWithFileSystemRepresentation:argument isDirectory:NO relativeToURL:nil];
}

static int FinishOutput(void) {
    if (fflush(stdout) == EOF || ferror(stdout))
        return PrintError(@"could not write output");
    return 0;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSString *problem = nil;
        NSDictionary *theme = ReadTheme(&problem);
        if (!theme) return PrintError(problem);
        NSDictionary *initial = Document(@"");
        if (argc == 1) {
            NSApplication *app = NSApplication.sharedApplication;
            [app setActivationPolicy:NSApplicationActivationPolicyRegular];
            static Editor *editor;
            editor = [Editor new];
            app.delegate = editor;
            [editor showWindowWithTheme:theme document:initial];
            [app activateIgnoringOtherApps:YES];
            [app run];
            return 0;
        }

        const char *command = argv[1];
        if (argc == 2 && strcmp(command, "--check-startup") == 0) {
            puts("startup ok");
            return FinishOutput();
        }
        BOOL show = argc == 3 && strcmp(command, "--show") == 0;
        BOOL cancel = argc == 3 && strcmp(command, "--cancel-save") == 0;
        BOOL save = argc == 4 && strcmp(command, "--save") == 0;
        if (!(show || cancel || save))
            return PrintError(@"usage: --check-startup | --show FILE | --save INPUT OUTPUT | --cancel-save INPUT");
        NSURL *source = FileURL(argv[2]);
        NSURL *destination = save ? FileURL(argv[3]) : nil;
        if (!source || (save && !destination))
            return PrintError(@"expected a nonempty UTF-8 file path");
        NSDictionary *document = ReadDocument(source, &problem);
        if (!document) return PrintError(problem);
        if (show) {
            NSData *text = [document[@"document"][@"text"] dataUsingEncoding:NSUTF8StringEncoding];
            fwrite(text.bytes, 1, text.length, stdout);
            putchar('\n');
        } else {
            NSString *status = SaveDocument(document, destination, &problem);
            if (!status) return PrintError(problem);
            puts(status.UTF8String);
        }
        return FinishOutput();
    }
}
