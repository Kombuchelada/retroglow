//! What is particular to Linux: telling the mouse's command interface from its other two,
//! and the entry that starts the helper at login.
#![cfg(target_os = "linux")]

use std::path::Path;

use retroglow_engine::helper::autostart;
use retroglow_engine::transport::is_command_interface;

/// `uevent` of each of the mouse's three hidraw devices, as the kernel gives it. They differ
/// only in the interface number at the end of `HID_PHYS`.
fn uevent(interface: u8) -> String {
    format!(
        "DRIVER=hid-generic\nHID_ID=0003:00003233:0000000B\nHID_NAME=DuckyChannel International Co., Ltd. Ducky Secret M Retro\n\
         HID_PHYS=usb-0000:13:00.0-2.2/input{interface}\nHID_UNIQ=\nMODALIAS=hid:b0003g0001v00003233p0000000B\n"
    )
}

#[test]
fn only_the_vendor_interface_of_the_mouse_is_the_one_commands_go_to() {
    // The report descriptors read from the mouse, kept in docs/device.
    let pointer = include_bytes!("../../docs/device/interface-0-report-descriptor.bin");
    let commands = include_bytes!("../../docs/device/interface-1-report-descriptor.bin");
    let keys = include_bytes!("../../docs/device/interface-2-report-descriptor.bin");

    assert!(is_command_interface(&uevent(1), commands));
    assert!(!is_command_interface(&uevent(0), pointer), "the pointer itself");
    assert!(!is_command_interface(&uevent(2), keys), "its media and system keys");

    // Another device with a vendor-defined interface of the same shape: this desk's monitor.
    let monitor = "DRIVER=hid-generic\nHID_ID=0003:00000BDA:00001100\nHID_NAME=Realtek HID Device\n";
    assert!(!is_command_interface(monitor, commands));
}

#[test]
fn the_login_entry_runs_the_helper_from_wherever_the_engine_is() {
    assert_eq!(
        autostart::entry(Path::new("/usr/bin/retroglow-engine")),
        "[Desktop Entry]\nType=Application\nName=Retroglow helper\n\
         Comment=Puts the mouse's color back when it is plugged in\n\
         Exec=\"/usr/bin/retroglow-engine\" --background\nIcon=retroglow\nNoDisplay=true\nX-GNOME-Autostart-enabled=true\n"
    );
}

#[test]
fn a_path_with_characters_the_desktop_would_take_as_its_own_is_escaped() {
    // Per the Desktop Entry Specification: inside the quotes a backslash before ", `, $ and
    // \, each backslash doubled again for the string it sits in, and % doubled.
    let entry = autostart::entry(Path::new("/home/me/My Apps/100% $HOME/a\"b\\c/retroglow-engine"));
    let exec = entry.lines().find(|line| line.starts_with("Exec=")).expect("an Exec line");
    assert_eq!(exec, r#"Exec="/home/me/My Apps/100%% \\$HOME/a\\"b\\\\c/retroglow-engine" --background"#);
}
