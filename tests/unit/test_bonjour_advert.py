"""deploy/bonjour-advert.sh: the Avahi service file the iOS app finds the Pi by."""

import os
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "deploy" / "bonjour-advert.sh"

pytestmark = pytest.mark.skipif(shutil.which("bash") is None, reason="needs bash")


def run(tmp_path: Path, config: Path) -> Path:
    services = tmp_path / "avahi" / "services"
    services.parent.mkdir(exist_ok=True)
    env = {**os.environ, "AVAHI_SERVICES_DIR": str(services)}
    subprocess.run(["bash", str(SCRIPT), str(config)], check=True, env=env)
    return services / "buoycast.service"


def test_uses_the_configured_port(tmp_path):
    config = tmp_path / "config.toml"
    config.write_text("[server]\nport = 9090\n")
    text = run(tmp_path, config).read_text()
    assert "<type>_buoycast._tcp</type>" in text
    assert "<port>9090</port>" in text


def test_defaults_to_8080_without_a_config(tmp_path):
    text = run(tmp_path, tmp_path / "missing.toml").read_text()
    assert "<port>8080</port>" in text


def test_leaves_an_unchanged_file_alone(tmp_path):
    config = tmp_path / "config.toml"
    config.write_text("")
    advert = run(tmp_path, config)
    os.utime(advert, (0, 0))
    run(tmp_path, config)
    assert advert.stat().st_mtime == 0


def test_no_avahi_means_nothing_to_do(tmp_path):
    env = {**os.environ, "AVAHI_SERVICES_DIR": str(tmp_path / "no-avahi" / "services")}
    subprocess.run(["bash", str(SCRIPT), str(tmp_path / "c.toml")], check=True, env=env)
    assert not (tmp_path / "no-avahi").exists()


def test_service_runs_it_as_root_before_starting():
    # The 0.3.2 updater installs the new unit but has no Bonjour step of its
    # own; this ExecStartPre is what gets the advert onto upgraded Pis.
    unit = (ROOT / "deploy" / "buoycast.service").read_text()
    assert (
        "ExecStartPre=-+/bin/bash /opt/buoycast/current/deploy/bonjour-advert.sh"
        " /opt/buoycast/config.toml" in unit
    )
