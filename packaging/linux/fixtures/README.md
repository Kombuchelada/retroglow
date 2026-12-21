# The mouse, as udev sees it

`ducky-secret-m-retro.umockdev` is a recording of a Ducky Secret M Retro (firmware V1.00.07)
plugged into a Linux machine: the USB device, its three interfaces, and the `hidraw` node of
each. `scripts/linux-packages-check.sh` gives it to each distribution's udev with
[umockdev](https://github.com/martinpitt/umockdev), to check
[the package's rule](../70-retroglow.rules) without a mouse.

It was made with `umockdev-record /dev/hidraw1 /dev/hidraw2 /dev/hidraw3`, then cut down by
hand: the hubs and controllers above the mouse are gone, the mouse sits at `usb1/1-1`, and
the counters that change while it's in use are left out. The descriptors and everything
else the mouse says about itself are as recorded.
