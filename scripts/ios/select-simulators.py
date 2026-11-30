"""Pick a native-glass phone and a compact pre-glass phone from installed runtimes."""
import json
import re
import subprocess
import sys

devices = json.loads(subprocess.check_output(
    ["xcrun", "simctl", "list", "devices", "available", "-j"], text=True))["devices"]
sdk = tuple(map(int, subprocess.check_output(
    ["xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"], text=True).strip().split(".")))


def version(runtime):
    return tuple(map(int, re.findall(r"\d+", runtime)))


def select(modern):
    runtimes = sorted((key for key in devices if "iOS" in key and (version(key)[0] >= 26) == modern),
                      key=lambda key: (version(key) == sdk, version(key)), reverse=True)
    for runtime in runtimes:
        phones = [phone for phone in devices[runtime] if phone.get("isAvailable", True)
                  and phone["name"].startswith("iPhone")]
        desired = "Pro Max" if modern else "SE (3rd generation)"
        phone = next((phone for phone in phones if desired in phone["name"]), None)
        if phone:
            print(f"{'Liquid Glass' if modern else 'Legacy material'}: {phone['name']} / {runtime}")
            return phone["udid"]
    raise SystemExit(f"missing {'iOS 26+ Pro Max' if modern else 'pre-iOS 26 iPhone SE'} runtime")


with open(sys.argv[1], "a") as output:
    output.write(f"udid={select(True)}\ncompact={select(False)}\n")
