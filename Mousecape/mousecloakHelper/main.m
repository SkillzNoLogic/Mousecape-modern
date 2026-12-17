//
//  main.m
//  Mousecape
//
//  Created by Alexander Zielenski on 6/18/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#import <Cocoa/Cocoa.h>
#import "HelperController.h"

int main(int argc, char * argv[]) {
    // Makes malloc give freed memory back, which halves what this process occupies. It is read before main, so start over
    // with it; the Info.plist asks for it too, but that only counts when the app is opened like a document.
    if (!getenv("MallocSpaceEfficient")) {
        setenv("MallocSpaceEfficient", "1", 1);
        execv([NSBundle mainBundle].executablePath.fileSystemRepresentation, argv);
    }

    @autoreleasepool {
        NSApplication *application = [NSApplication sharedApplication];
        static HelperController *controller;
        controller = [[HelperController alloc] init];
        application.delegate = controller;
        [application run];
        return EXIT_SUCCESS;
    }
}
