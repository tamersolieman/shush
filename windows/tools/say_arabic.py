"""Used by the GitHub build: speaks one Arabic sentence into arabic.wav for the app to hear."""
import wave

from piper import PiperVoice

voice = PiperVoice.load("ar_JO-kareem-medium.onnx")
with wave.open("arabic.wav", "wb") as out:
    voice.synthesize_wav("صباح الخير. اجتماع الفريق يوم الخميس الساعة العاشرة.", out)
