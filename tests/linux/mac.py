#!/usr/bin/python3 -I
"""Stands in for the macOS commands that efi-safe and tests/e2e.sh use. See tests/linux.sh.

A virtual disk is a file: the UUID of its EFI partition in the first MiB, then the partition.
The disk that is attached as disk2 is noted in /run/fakemac/disk2."""
import json
import os
import plistlib
import re
import subprocess
import sys
import uuid

ATTACHED = "/run/fakemac"
MIB = 1 << 20
SIZE = 64 * MIB
REAL = "/usr/bin/{}.real"


def fail(text):
    sys.exit(text)


def disks():
    return {disk: open(f"{ATTACHED}/{disk}").read() for disk in sorted(os.listdir(ATTACHED))}


def image_of(device):
    """The file behind a disk or its EFI partition."""
    match = re.fullmatch(r"(?:/dev/)?r?(disk\d+)(s1)?", device)
    return disks().get(match[1]) if match else None


def uuid_of(image):
    with open(image, "rb") as file:
        return file.read(36).decode()


def uname(args):
    if args in ([], ["-s"]):
        print("Darwin")
    else:
        os.execv(REAL.format("uname"), ["uname", *args])


def stat(args):
    if args[0] == "-f":
        args = ["-c", args[1].replace("%z", "%s"), *args[2:]]
    os.execv(REAL.format("stat"), ["stat", *args])


def caffeinate(args):
    os.execvp(args[1], args[1:])


def dd(args):
    values = dict(arg.split("=", 1) for arg in args)
    values["bs"] = values.get("bs", "512").replace("m", "M")
    for name, offset in (("if", "skip"), ("of", "seek")):
        if values.get(name, "").startswith("/dev/rdisk"):
            image = image_of(values[name]) or fail(f"dd: {values[name]}: No such file or directory")
            if values["bs"] != "1M":
                fail("stand-in for dd: a device needs bs=1m")
            values[name] = image
            values[offset] = str(int(values.get(offset, 0)) + 1)  # the partition begins after 1 MiB
            if name == "of":
                values["conv"] = "notrunc"
    os.execv(REAL.format("dd"), ["dd", *(f"{name}={value}" for name, value in values.items())])


def fsck_msdos(args):
    target, copy = args[-1], None
    if target.startswith("/dev/"):
        copy = f"/tmp/fsck.{os.getpid()}"
        with open(image_of(target), "rb") as disk, open(copy, "wb") as file:
            disk.seek(MIB)
            file.write(disk.read())
    code = subprocess.call(["/usr/sbin/fsck.fat", "-n", copy or target])
    if copy:
        os.remove(copy)
    sys.exit(1 if code else 0)


def hdiutil(args):
    if args[0] == "create":
        with open(args[-1] + ".sparseimage", "wb") as file:
            file.truncate(MIB + SIZE)
    elif args[0] == "attach":
        number = 2
        while f"disk{number}" in disks():
            number += 1
        with open(f"{ATTACHED}/disk{number}", "w") as file:
            file.write(os.path.realpath(args[-1]))
        print(f"/dev/disk{number}")
    elif args[0] == "detach":
        disk = os.path.basename(args[-1])
        if disk not in disks():
            fail(f"hdiutil: detach failed: {disk}")
        os.remove(f"{ATTACHED}/{disk}")
    else:
        fail(f"stand-in for hdiutil: {args}")


def diskutil(args):
    if args[0] == "partitionDisk":
        image = image_of(args[1])
        partition = image + ".partition"
        subprocess.check_call(["/usr/sbin/mkfs.fat", "-F", "32", "-C", partition, str(SIZE // 1024)], stdout=subprocess.DEVNULL)
        with open(image, "r+b") as disk, open(partition, "rb") as file:
            disk.write(str(uuid.uuid4()).upper().encode())
            disk.seek(MIB)
            disk.write(file.read())
        os.remove(partition)
    elif args[0] == "list" and "-plist" in args:
        partitions = [{"DiskUUID": uuid_of(image)} for image in disks().values()]
        print(plistlib.dumps({"AllDisksAndPartitions": [{"Partitions": partitions}]}).decode())
    elif args[0] == "list":
        for disk in disks():
            print(f"/dev/{disk} (disk image):")
            print(f"   1:                        EFI EFI                     67.1 MB    {disk}s1")
            print(f"   2:                  Apple_HFS efisafe                 4.0 GB     {disk}s2")
    elif args[0] == "info":
        diskutil_info(args[-1].replace("/dev/", ""))
    else:
        # Mounting is not imitated. The groups that need it run only on macOS.
        fail(f"stand-in for diskutil: {args}")


def diskutil_info(wanted):
    """A disk, a partition or the UUID of a partition."""
    for disk, image in disks().items():
        efi = {"DeviceIdentifier": f"{disk}s1", "Content": "EFI", "DiskUUID": uuid_of(image), "IOKitSize": SIZE, "MountPoint": ""}
        if wanted == disk:
            return print("   Virtual:                   Yes")
        if wanted == f"{disk}s2":
            return print(plistlib.dumps({**efi, "DeviceIdentifier": wanted, "Content": "Apple_HFS", "DiskUUID": "HFS"}).decode())
        if wanted in (efi["DeviceIdentifier"], efi["DiskUUID"]):
            return print(plistlib.dumps(efi).decode())
    fail(f"Could not find disk: {wanted}")


def plist_buddy(args):
    with open(args[2], "rb") as file:
        value = plistlib.load(file).get(args[1].removeprefix("Print :"))
    print(value) if value is not None else fail("Does Not Exist")


def plutil(args):
    action, path = args[0], args[-1]
    try:
        plist = {} if action == "-create" else plistlib.load(open(path, "rb"))
    except Exception as error:
        fail(f"{path}: {error}")
    if action == "-convert":
        print(plistlib.dumps(plist).decode(), end="")
    elif action == "-insert":
        plist[args[1]] = json.loads(args[3])
    elif action not in ("-create", "-lint"):
        fail(f"stand-in for plutil: {args}")
    if action in ("-create", "-insert"):
        with open(path, "wb") as file:
            plistlib.dump(plist, file)


COMMANDS = {
    "uname": uname, "stat": stat, "caffeinate": caffeinate, "dd": dd, "fsck_msdos": fsck_msdos,
    "hdiutil": hdiutil, "diskutil": diskutil, "PlistBuddy": plist_buddy, "plutil": plutil,
}
COMMANDS[os.path.basename(sys.argv[0])](sys.argv[1:])
