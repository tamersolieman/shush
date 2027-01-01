"""Used by the GitHub build: speaks a sentence in each language for the app to hear."""
import wave

from piper import PiperVoice

for model, name, text in [
    ("ar_JO-kareem-medium", "arabic.wav", "صباح الخير. اجتماع الفريق يوم الخميس الساعة العاشرة."),
    ("en_US-lessac-medium", "english.wav", "Good morning. The team meeting is on Thursday at ten o'clock."),
]:
    with wave.open(name, "wb") as out:
        PiperVoice.load(model + ".onnx").synthesize_wav(text, out)
