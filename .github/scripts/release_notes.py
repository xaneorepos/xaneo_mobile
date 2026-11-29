import argparse
from pathlib import Path


def get_devlog(changelog_path: Path, version: str) -> str:
    if not changelog_path.is_file():
        return ""

    sections: dict[str, list[str]] = {}
    current = None
    for line in changelog_path.read_text(encoding="utf-8").splitlines():
        if line.startswith("## "):
            heading = line[3:].strip().removeprefix("v")
            current = sections.setdefault(heading, [])
        elif current is not None:
            current.append(line)

    for heading in (version.strip().removeprefix("v"), "Unreleased"):
        content = "\n".join(sections.get(heading, [])).strip()
        if content:
            return content
    return ""


def main():
    parser = argparse.ArgumentParser(description="Prepare Xaneo Mobile release notes")
    parser.add_argument("version")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()

    changelog_path = Path(__file__).resolve().parents[2] / "CHANGELOG.md"
    devlog = get_devlog(changelog_path, args.version)
    args.output.write_text(f"## Девлог\n\n{devlog}\n" if devlog else "", encoding="utf-8")
    if not devlog:
        print("::warning::No release notes found for this build in CHANGELOG.md")


if __name__ == "__main__":
    main()
