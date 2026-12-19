//! What is particular to Windows and macOS: picking the mouse's command interface out of
//! hidapi's list, which holds every HID device on the machine.
#![cfg(not(target_os = "linux"))]

use retroglow_engine::transport::is_command_interface;

#[test]
fn only_the_vendor_interface_of_the_mouse_is_the_one_commands_go_to() {
    // The mouse's three interfaces by their usage pages, as docs/device has them.
    assert!(is_command_interface(0x3233, 0x000B, 0xFF00));
    assert!(!is_command_interface(0x3233, 0x000B, 0x0001), "the pointer itself");
    assert!(!is_command_interface(0x3233, 0x000B, 0x000C), "its media keys");

    // What a MacBook lists ahead of the mouse with the same vendor-defined page.
    assert!(!is_command_interface(0x0000, 0x0000, 0xFF00), "Apple Internal Keyboard / Trackpad");
    assert!(!is_command_interface(0x05AC, 0x0000, 0xFF00), "Keyboard Backlight");
    assert!(!is_command_interface(0x05AC, 0x8104, 0xFF00), "the lid's motion sensors");
}
