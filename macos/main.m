#import "PetController.h"

int main(void)
{
    @autoreleasepool {
        NSApplication *application = NSApplication.sharedApplication;
        __attribute__((objc_precise_lifetime)) BSPetController *controller = [BSPetController new];
        application.delegate = controller;
        [application setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [application run];
    }
    return 0;
}
