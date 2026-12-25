"""Escribe VERSION (la de Recursos/Info.plist, como 1.15) y SEMVER (con sus tres números, como 1.15.0) para GitHub."""
import pathlib
import plistlib

plist = pathlib.Path(__file__).resolve().parent.parent / "Recursos" / "Info.plist"
version = plistlib.loads(plist.read_bytes())["CFBundleShortVersionString"]
print(f"VERSION={version}")
print("SEMVER=" + ".".join((version.split(".") + ["0", "0"])[:3]))
