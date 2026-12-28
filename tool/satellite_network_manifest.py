"""Android manifest opt-in for carrier-provided constrained satellite data."""
import re

META_DATA_NAME = "android.telephony.PROPERTY_SATELLITE_DATA_OPTIMIZED"


def add_satellite_optimization_metadata(manifest: str, package_name: str) -> str:
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*(?:\.[A-Za-z][A-Za-z0-9_]*)+", package_name):
        raise ValueError("Invalid Android application ID")
    if META_DATA_NAME in manifest:
        # Do not silently accept a mismatched package marker.
        expected = f'android:value="{package_name}"'
        if expected not in manifest:
            raise ValueError("Satellite optimization metadata uses a different application ID")
        return manifest
    application_close = "    </application>"
    if application_close not in manifest:
        raise ValueError("Android manifest has no application closing tag")
    declaration = (
        f'        <meta-data android:name="{META_DATA_NAME}" '
        f'android:value="{package_name}" />\n'
    )
    return manifest.replace(application_close, declaration + application_close, 1)
