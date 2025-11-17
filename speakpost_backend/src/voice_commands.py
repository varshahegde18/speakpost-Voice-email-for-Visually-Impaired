import speech_recognition as sr
import re

# Function to capture speech input
def capture_speech():
    recognizer = sr.Recognizer()
    with sr.Microphone() as source:
        print("🎤 Listening... Speak now:")
        try:
            audio = recognizer.listen(source)
            text = recognizer.recognize_google(audio)
            print(f"✅ You said: {text}")
            return text
        except sr.UnknownValueError:
            print("❌ Sorry, I couldn't understand that.")
            return None
        except sr.RequestError as e:
            print(f"❌ Error with the speech recognition service: {e}")
            return None

# Function to validate and clean email input
def validate_email(email):
    email = email.replace(" at ", "@").replace(" dot ", ".").replace(" ", "").lower()
    if re.match(r"^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$", email):
        return email
    else:
        print("❌ Invalid email address format.")
        return None
