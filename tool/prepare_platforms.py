# Install the opt-in Android satellite bridge after Flutter has generated its native scaffold.
from satellite_android import configure_satellite_android
configure_satellite_android(Path(".ci_scaffold/android"), Path.cwd())

# Firebase Auth's current Apple SDK baseline is iOS 13; keep generated Runner/Pods aligned.