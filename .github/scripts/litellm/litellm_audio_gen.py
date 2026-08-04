"""Generate a tiny one-off MP3 file using gTTS.

This utility is intentionally minimal for ad-hoc creation of a short audio
sample that can be used by LiteLLM audio-model sanity checks.
The output is written to the local test_content folder.
"""

from pathlib import Path

from gtts import gTTS

# Text spoken in the generated audio sample.
SPEECH_TEXT = "Hello"

# Language code expected by gTTS.
LANGUAGE_CODE = "en"

# Output audio filename written in the test_content folder.
OUTPUT_FILENAME = f"test_audio_content_({SPEECH_TEXT}).mp3"

# Folder where generated test audio is stored.
OUTPUT_DIR = Path(__file__).resolve().parent / "test_content"


def main() -> None:
    """Create an MP3 file using the configured text and language."""
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    output_path = OUTPUT_DIR / OUTPUT_FILENAME

    if output_path.exists():
        output_path.unlink()

    tts = gTTS(SPEECH_TEXT, lang=LANGUAGE_CODE)
    tts.save(str(output_path))


if __name__ == "__main__":
    main()
