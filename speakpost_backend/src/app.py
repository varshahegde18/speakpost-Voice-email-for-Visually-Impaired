import email
from flask import Flask, request, jsonify, redirect, session
from flask_cors import CORS
import os
from datetime import datetime, timedelta
from google_auth_oauthlib.flow import Flow
from googleapiclient.discovery import build
from pymongo import MongoClient
import requests
import traceback
import mimetypes
from flask import send_from_directory
# from vosk import Model, KaldiRecognizer
import wave
import json
# from deepgram import Deepgram
# from flask_socketio import SocketIO, emit
import asyncio
# import websockets
from email.mime.multipart import MIMEMultipart
from email.mime.text import MIMEText
from email.mime.base import MIMEBase
from email import encoders
import smtplib
import base64
import speech_recognition as sr
import pyttsx3
import threading
from bson import ObjectId
from bs4 import BeautifulSoup
import pytz
import re
from google.oauth2.credentials import Credentials
from google.auth.transport.requests import Request
from email.utils import parsedate_to_datetime
from google.auth.transport.requests import Request
from pymongo import MongoClient
from bson.objectid import ObjectId

app = Flask(__name__)
app.secret_key = os.urandom(24)
CORS(app, supports_credentials=True)

# MongoDB setup
client = MongoClient('mongodb://localhost:27017/')
db = client['speakpost']
users_collection = db['users']
inbox_collection = db['inbox']
bin_collection = db['bin']
drafts_collection = db['drafts']
emails_collection = db['emails']

# print(f"Using database: {db.name}, bin_collection: {bin_collection.name}")
collections = db.list_collection_names()
print(f"Available collections: {collections}")


# OAuth setup
os.environ['OAUTHLIB_INSECURE_TRANSPORT'] = '1'
client_secrets_file = 'client_secret.json'
SCOPES = [
    'openid',
    'https://www.googleapis.com/auth/userinfo.email',
    'https://www.googleapis.com/auth/userinfo.profile',
    'https://www.googleapis.com/auth/gmail.readonly',  
    'https://mail.google.com/',
]
CLIENT_ID = '847930309075-fkqum30gqddr9mqffvduk86pqerq057l.apps.googleusercontent.com'
CLIENT_SECRET = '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'
OAUTH_REDIRECT_URI = 'http://localhost:5000/auth/callback'  

FRONTEND_REDIRECT_URI = 'http://localhost:8080'

# Email server settings
SMTP_SERVER = "smtp.gmail.com"
SMTP_PORT = 587
ATTACHMENT_FOLDER = 'attachments/'
os.makedirs(ATTACHMENT_FOLDER, exist_ok=True)

# Helper function for Gmail API
def get_gmail_service(email):
    try:
        user = users_collection.find_one({"email": email})
        if not user:
            raise Exception("User not found")
        if 'access_token' not in user or 'refresh_token' not in user:
            print(f"Missing tokens for {email}: {user}")
            raise Exception("User not authenticated or tokens missing")
        
        # Log user document for debugging
        print(f"User document for {email}: {user}")
        
        creds = Credentials(
            token=user['access_token'],
            refresh_token=user.get('refresh_token'),
            token_uri='https://oauth2.googleapis.com/token',
            client_id=CLIENT_ID,  # Use hardcoded CLIENT_ID
            client_secret=CLIENT_SECRET,  # Use hardcoded CLIENT_SECRET
            scopes=['https://www.googleapis.com/auth/gmail.modify']
        )
        
        if creds.expired and creds.refresh_token:
            try:
                print(f"Access token expired for {email}, refreshing...")
                creds.refresh(Request())
                users_collection.update_one(
                    {"email": email},
                    {
                        "$set": {
                            "access_token": creds.token,
                            "refresh_token": creds.refresh_token,
                            "expires_at": creds.expiry.isoformat()
                        }
                    }
                )
                print(f"Access token refreshed for {email}")
            except Exception as e:
                print(f"Failed to refresh token for {email}: {e}")
                raise Exception(f"Token refresh failed: {str(e)}")
        
        return build('gmail', 'v1', credentials=creds)
    except Exception as e:
        print(f"Failed to get Gmail service for {email}: {e}")
        raise

# OAuth Routes
@app.route('/auth/login')
def login():
    flow = Flow.from_client_secrets_file(client_secrets_file, scopes=SCOPES)
    flow.redirect_uri = OAUTH_REDIRECT_URI
    authorization_url, state = flow.authorization_url(
        access_type='offline', include_granted_scopes='true', prompt='select_account'
    )
    session['state'] = state
    print(f"Stored state: {state}")
    return redirect(authorization_url)

@app.route('/auth/callback')
def auth_callback():
    try:
        state = session.get('state')
        if not state or state != request.args.get('state'):
            print("Invalid state parameter in auth callback")
            return jsonify({"status": "failure", "error": "Invalid state parameter"}), 400, {
                'Access-Control-Allow-Origin': '*'
            }

        flow = Flow.from_client_secrets_file(
            client_secrets_file,  # Use client_secrets_file from global scope
            scopes=SCOPES,
            state=state
        )
        flow.redirect_uri = OAUTH_REDIRECT_URI
        flow.fetch_token(code=request.args.get('code'))
        creds = flow.credentials

        # Fetch email using Gmail API
        service = build('gmail', 'v1', credentials=creds)
        profile = service.users().getProfile(userId='me').execute()
        email = profile.get('emailAddress')
        if not email:
            print("Failed to retrieve email from Gmail API")
            return jsonify({"status": "failure", "error": "Failed to retrieve email"}), 400, {
                'Access-Control-Allow-Origin': '*'
            }

        users_collection.update_one(
            {"email": email},
            {
                "$set": {
                    "access_token": creds.token,
                    "refresh_token": creds.refresh_token,
                    "token_uri": 'https://oauth2.googleapis.com/token',
                    "client_id": CLIENT_ID,  # Use hardcoded CLIENT_ID
                    "client_secret": CLIENT_SECRET,  # Use hardcoded CLIENT_SECRET
                    "expires_at": creds.expiry.isoformat() if creds.expiry else None
                }
            },
            upsert=True
        )
        print(f"Stored tokens for {email}: access_token={creds.token}, refresh_token={creds.refresh_token}, client_id={CLIENT_ID}, client_secret={CLIENT_SECRET}")
        return redirect(f"{FRONTEND_REDIRECT_URI}/login?email={email}&access_token={creds.token}")
    except Exception as e:
        print(f"Error in auth callback: {e}")
        return jsonify({"status": "failure", "error": str(e)}), 500, {
            'Access-Control-Allow-Origin': '*'
        }

@app.route('/check_login')
def check_login():
    email = request.args.get('email')
    print(f"Checking login for email: {email}")
    
    if not email:
        print('Missing email parameter')
        return jsonify({'status': 'error', 'message': 'Missing email parameter'}), 400

    user = users_collection.find_one({'email': email})
    if not user or 'access_token' not in user:
        print(f"Missing tokens for {email}")
        return jsonify({'status': 'error', 'message': 'Missing tokens'}), 401

    auth_header = request.headers.get('Authorization')
    if not auth_header or not auth_header.startswith('Bearer '):
        print(f"Missing or invalid Authorization header for {email}")
        return jsonify({'status': 'error', 'message': 'Missing or invalid Authorization header'}), 401

    received_token = auth_header.split(' ')[1]
    if received_token != user['access_token']:
        print(f"Invalid access token for {email}: received {received_token}, expected {user['access_token']}")
        return jsonify({'status': 'error', 'message': 'Invalid access token'}), 401

    print(f"Login valid for {email}")
    return jsonify({'status': 'success', 'message': 'Login valid'})


@app.route('/refresh_token', methods=['POST'])
def refresh_token():
    email = request.json.get('email')
    user = users_collection.find_one({'email': email})
    if not user or 'refresh_token' not in user:
        print(f'refresh_token: No refresh token found for {email}')
        return jsonify({'status': 'error', 'message': 'No refresh token found'}), 401

    data = {
        'client_id': CLIENT_ID,
        'client_secret': CLIENT_SECRET,
        'refresh_token': user['refresh_token'],
        'grant_type': 'refresh_token'
    }
    response = requests.post('https://oauth2.googleapis.com/token', data=data)
    if response.status_code != 200:
        print(f'refresh_token: Failed to refresh token for {email}: {response.text}')
        return jsonify({'status': 'error', 'message': 'Failed to refresh token'}), 400

    token_data = response.json()
    new_access_token = token_data['access_token']
    expires_in = token_data['expires_in']
    
    users_collection.update_one(
        {'email': email},
        {
            '$set': {
                'access_token': new_access_token,
                'expires_at': (datetime.utcnow() + timedelta(seconds=expires_in)).isoformat()
            }
        }
    )
    print(f'refresh_token: Success for {email}, new_access_token: {new_access_token}')
    return jsonify({'status': 'success', 'access_token': new_access_token})

@app.route('/get_users', methods=['GET'])
def get_users():
    users = users_collection.find({}, {'email': 1, '_id': 0})
    emails = [user['email'] for user in users]
    print(f'get_users: Returning emails {emails}')
    return jsonify({'status': 'success', 'emails': emails})

@app.route('/get_user_token')
def get_user_token():
    email = request.args.get('email')
    print(f"Fetching token for {email}")
    if not email:
        print('Missing email parameter')
        return jsonify({'status': 'error', 'message': 'Missing email parameter'}), 400

    user = users_collection.find_one({'email': email})
    if not user or 'access_token' not in user:
        print(f"No user or token found for {email}")
        return jsonify({'status': 'error', 'message': 'User not found or not authenticated'}), 404

    print(f"Returning token for {email}")
    return jsonify({
        'status': 'success',
        'access_token': user['access_token']
    })

# Email Routes
@app.route('/transcribe_audio_deepgram', methods=['POST'])
def transcribe_audio_deepgram():
    if 'audio' not in request.files:
        return jsonify({"error": "No audio file uploaded"}), 400
    audio_file = request.files['audio']
    temp_path = 'temp_audio.wav'
    audio_file.save(temp_path)
    try:
        loop = asyncio.new_event_loop()
        asyncio.set_event_loop(loop)
        result = loop.run_until_complete(deepgram_transcribe(temp_path))
        os.remove(temp_path)
        return jsonify({"transcription": result})
    except Exception as e:
        print(f"Error transcribing audio: {e}")
        return jsonify({"error": str(e)}), 500

DEEPGRAM_API_KEY = "00d2cc6763035b161be8f49f94bd494e19203611"

async def deepgram_transcribe(file_path):
    deepgram = Deepgram(DEEPGRAM_API_KEY)
    with open(file_path, 'rb') as audio:
        source = {'buffer': audio, 'mimetype': 'audio/wav'}
        response = await deepgram.transcription.prerecorded(source, {'punctuate': True})
        return response['results']['channels'][0]['alternatives'][0]['transcript']

@app.route('/attachment/<filename>', methods=['GET'])
def get_attachment(filename):
    try:
        return send_from_directory(
            ATTACHMENT_FOLDER, filename, as_attachment=False,
            mimetype='application/octet-stream'
        )
    except Exception as e:
        print(f"Error serving attachment: {e}")
        return jsonify({"status": "failure", "error": "Failed to retrieve attachment"}), 500

def filter_email_body(body):
    cleaned_body = body
    cleaned_body = re.sub(r'\r\n|\r|\n', '\n', cleaned_body).strip()
    cleaned_body = re.sub(r'\s+', ' ', cleaned_body)
    cleaned_body = re.sub(r'--\s.*$', '', cleaned_body, flags=re.MULTILINE)
    cleaned_body = re.sub(r'(Best regards|Kind regards|Cheers|Sincerely|Thanks,|Sent from my.*)$', '', cleaned_body, flags=re.MULTILINE | re.IGNORECASE)
    cleaned_body = re.sub(r'^\s*>.*$', '', cleaned_body, flags=re.MULTILINE)
    cleaned_body = re.sub(r'On\s.*wrote:.*$', '', cleaned_body, flags=re.MULTILINE | re.IGNORECASE)
    cleaned_body = re.sub(r'This email is confidential.*$', '', cleaned_body, flags=re.MULTILINE | re.IGNORECASE)
    cleaned_body = re.sub(r'Unsubscribe.*$', '', cleaned_body, flags=re.MULTILINE | re.IGNORECASE)
    cleaned_body = re.sub(r'(Click here|Shop now|Offer ends|Limited time|Buy now).*', '', cleaned_body, flags=re.MULTILINE | re.IGNORECASE)
    cleaned_body = re.sub(r'<[^>]+>', '', cleaned_body)
    cleaned_body = '\n'.join(line for line in cleaned_body.split('\n') if line.strip())
    cleaned_body = cleaned_body.strip()
    return cleaned_body if cleaned_body else "No message content available."

from google.auth.transport.requests import Request


@app.route('/fetch_inbox', methods=['GET', 'OPTIONS'])
def fetch_inbox():
    if request.method == 'OPTIONS':
        return '', 200, {
            'Access-Control-Allow-Origin': '*',
            'Access-Control-Allow-Methods': 'GET, OPTIONS',
            'Access-Control-Allow-Headers': 'Content-Type, Authorization'
        }
    try:
        email = request.args.get('email')
        print(f"Fetching inbox for email: {email}")
        if not email or email == 'unknown':
            print(f"Invalid email parameter: {email}")
            return jsonify({"status": "failure", "error": "Valid email is required"}), 400, {
                'Access-Control-Allow-Origin': '*'
            }
        
        auth_header = request.headers.get('Authorization')
        if not auth_header or not auth_header.startswith('Bearer '):
            print(f"Missing or invalid Authorization header for {email}")
            return jsonify({"status": "failure", "error": "Missing or invalid Authorization header"}), 401, {
                'Access-Control-Allow-Origin': '*'
            }

        user = users_collection.find_one({"email": email})
        if not user:
            print(f"User not found in users_collection for email: {email}")
            return jsonify({"status": "failure", "error": "User not authenticated. Please sign in again."}), 401, {
                'Access-Control-Allow-Origin': '*'
            }
        
        received_token = auth_header.split(' ')[1]
        if not user.get('access_token') or received_token != user['access_token']:
            print(f"Invalid or missing access token for {email}: received {received_token}, expected {user.get('access_token')}")
            return jsonify({"status": "failure", "error": "Invalid access token. Please sign in again."}), 401, {
                'Access-Control-Allow-Origin': '*'
            }

        creds = Credentials(
            token=user.get('access_token'),
            refresh_token=user.get('refresh_token'),
            token_uri='https://oauth2.googleapis.com/token',
            client_id=CLIENT_ID,  # Use hardcoded CLIENT_ID
            client_secret=CLIENT_SECRET,  # Use hardcoded CLIENT_SECRET
            scopes=['https://www.googleapis.com/auth/gmail.readonly']
        )
        
        if not creds.valid and creds.refresh_token:
            try:
                print(f"Access token expired for {email}, refreshing...")
                creds.refresh(Request())
                users_collection.update_one(
                    {"email": email},
                    {"$set": {"access_token": creds.token, "expires_at": creds.expiry.isoformat()}}
                )
                print(f"Access token refreshed for {email}")
            except Exception as e:
                print(f"Failed to refresh token for {email}: {e}")
                return jsonify({"status": "failure", "error": "Token refresh failed. Please re-authenticate."}), 401, {
                    'Access-Control-Allow-Origin': '*'
                }
        
        if not creds.valid:
            print(f"Invalid or expired token for {email}")
            return jsonify({"status": "failure", "error": "Invalid or expired token. Please re-authenticate."}), 401, {
                'Access-Control-Allow-Origin': '*'
            }
        
        gmail_service = build('gmail', 'v1', credentials=creds)
        
        try:
            results = gmail_service.users().messages().list(
                userId='me',
                labelIds=['INBOX'],
                maxResults=10
            ).execute()
        except HttpError as e:
            print(f"Gmail API error for {email}: {e}")
            return jsonify({"status": "failure", "error": f"Gmail API error: {str(e)}"}), 500, {
                'Access-Control-Allow-Origin': '*'
            }
        
        messages = results.get('messages', [])
        print(f"Found {len(messages)} messages in Gmail inbox for {email}")
        
        emails_collection.delete_many({"email": email, "type": "inbox"})
        print(f"Cleared existing inbox emails from emails_collection for {email}")
        
        emails = []
        for message in messages:
            msg = gmail_service.users().messages().get(
                userId='me',
                id=message['id'],
                format='full'
            ).execute()
            
            headers = msg['payload']['headers']
            sender = next((h['value'] for h in headers if h['name'].lower() == 'from'), '')
            subject = next((h['value'] for h in headers if h['name'].lower() == 'subject'), '')
            date = next((h['value'] for h in headers if h['name'].lower() == 'date'), '')
            message_id = msg['id']
            
            body = ''
            if 'parts' in msg['payload']:
                for part in msg['payload']['parts']:
                    if part['mimeType'] == 'text/plain':
                        body = base64.urlsafe_b64decode(part['body']['data']).decode('utf-8', errors='ignore')
                        break
            elif 'data' in msg['payload']['body']:
                body = base64.urlsafe_b64decode(msg['payload']['body']['data']).decode('utf-8', errors='ignore')
            
            print(f"Processing Gmail email: message_id={message_id}, subject={subject}, date={date}")
            
            email_data = {
                "_id": ObjectId(),
                "email": email,
                "sender": sender,
                "subject": subject,
                "body": body,
                "timestamp": date,
                "message_id": message_id,
                "type": "inbox"
            }
            try:
                emails_collection.insert_one(email_data)
                print(f"Inserted Gmail email with message_id {message_id} for {email} into emails_collection")
            except Exception as e:
                print(f"Failed to insert Gmail email with message_id {message_id} for {email}: {e}")
                continue
            
            email_data["_id"] = str(email_data["_id"])
            emails.append(email_data)
        
        recovered_emails = list(inbox_collection.find({"email": email, "type": "inbox"}))
        print(f"Found {len(recovered_emails)} recovered emails in inbox_collection for {email}")
        
        for recovered_email in recovered_emails:
            formatted_email = {
                "_id": str(recovered_email["_id"]),
                "email": recovered_email.get("email"),
                "sender": recovered_email.get("from", recovered_email.get("sender")),
                "subject": recovered_email.get("subject"),
                "body": recovered_email.get("body"),
                "timestamp": recovered_email.get("date", recovered_email.get("timestamp")),
                "message_id": recovered_email.get("message_id", str(recovered_email["_id"])),
                "type": recovered_email.get("type", "inbox")
            }
            print(f"Processing recovered email: message_id={formatted_email['message_id']}, subject={formatted_email['subject']}")
            emails.append(formatted_email)
        
        emails.sort(key=lambda x: x['timestamp'], reverse=True)
        
        print(f"Fetched and stored {len(emails)} total inbox emails for {email} (Gmail: {len(messages)}, Recovered: {len(recovered_emails)})")
        return jsonify({"status": "success", "emails": emails}), 200, {
            'Access-Control-Allow-Origin': '*'
        }
    except Exception as e:
        print(f"Error fetching inbox for {email}: {e}")
        return jsonify({"status": "failure", "error": str(e)}), 500, {
            'Access-Control-Allow-Origin': '*'
        }
    
from googleapiclient.errors import HttpError
   
# STT/TTS Functions
engine = pyttsx3.init()

def speak_text(text):
    def speak():
        engine.say(text)
        engine.runAndWait()
    threading.Thread(target=speak).start()

def recognize_speech():
    recognizer = sr.Recognizer()
    with sr.Microphone() as source:
        print("Listening...")
        speak_text("Please speak now.")
        audio = recognizer.listen(source)
        try:
            text = recognizer.recognize_google(audio)
            print(f"Recognized speech: {text}")
            return text
        except sr.UnknownValueError:
            return "Sorry, I could not understand the audio."
        except sr.RequestError as e:
            return f"Error with the speech recognition service: {e}"

EMAIL_REGEX = r'^[a-zA-Z0-9_.+-]+@[a-zA-Z0-9-]+\.[a-zA-Z0-9-.]+$'

@app.route('/compose_email_with_voice', methods=['POST'])
def compose_email_with_voice():
    try:
        user_email = request.json.get('user_email')
        if not user_email:
            return jsonify({"status": "failure", "error": "User email required"}), 400
        
        user = users_collection.find_one({'email': user_email})
        if not user:
            return jsonify({"status": "failure", "error": "User not authenticated"}), 401

        speak_text("Who do you want to send the email to?")
        recipient = recognize_speech().strip()
        if not re.match(EMAIL_REGEX, recipient):
            return jsonify({
                "status": "failure",
                "error": "Invalid email format. Please enter a valid email address."
            }), 400
        speak_text("What is the subject of the email?")
        subject = recognize_speech().strip()
        speak_text("What would you like to say in the email body?")
        body = recognize_speech().strip()
        if not subject:
            return jsonify({
                "status": "failure",
                "error": "Email subject cannot be empty."
            }), 422
        if not body:
            return jsonify({
                "status": "failure",
                "error": "Email body cannot be empty."
            }), 422
        speak_text("Do you want to add an attachment? Please say yes or no.")
        attachment_response = recognize_speech().lower()
        attachment_path = None
        if attachment_response == "yes":
            speak_text("Please provide the file path of the attachment.")
            attachment_path = recognize_speech().strip()
        
        email_data = {
            "recipient": recipient,
            "subject": subject,
            "body": body,
            "attachment_path": attachment_path if attachment_path else None,
            "user_email": user_email
        }
        return send_email_route(email_data)
    except Exception as e:
        print(f"Error composing email for {user_email}: {e}")
        return jsonify({
            "status": "failure",
            "error": f"An unexpected error occurred: {str(e)}"
        }), 500

@app.route('/send_email', methods=['POST', 'OPTIONS'])
def send_email_route(data=None):
    if request.method == 'OPTIONS':
        return '', 200, {
            'Access-Control-Allow-Origin': '*',
            'Access-Control-Allow-Methods': 'POST',
            'Access-Control-Allow-Headers': 'Content-Type'
        }

    try:
        if not data:
            data = request.json
        recipient = data.get('recipient')
        subject = data.get('subject')
        body = data.get('body')
        attachment_path = data.get('attachment_path')
        attachment_bytes = data.get('attachment')
        attachment_name = data.get('attachment_name')
        user_email = data.get('email')
        if not recipient or not subject or not body or not user_email:
            return jsonify({"status": "failure", "error": "Recipient, subject, body, and email are required."}), 400, {
                'Access-Control-Allow-Origin': '*'
            }

        user = users_collection.find_one({"email": user_email})
        if not user:
            return jsonify({"status": "failure", "error": "User not authenticated"}), 401, {
                'Access-Control-Allow-Origin': '*'
            }

        gmail_service = get_gmail_service(user_email)
        msg = MIMEMultipart()
        msg['From'] = user_email
        msg['To'] = recipient
        msg['Subject'] = subject
        msg.attach(MIMEText(body, 'plain'))
        attachment_url = None

        if attachment_bytes:
            attachment_data = base64.b64decode(attachment_bytes)
            if not attachment_name:
                attachment_name = "unnamed_attachment"
            attachment_folder = 'attachments'
            if not os.path.exists(attachment_folder):
                os.makedirs(attachment_folder)
            attachment_path = os.path.join(attachment_folder, attachment_name)
            with open(attachment_path, 'wb') as f:
                f.write(attachment_data)
        if attachment_path and os.path.exists(attachment_path):
            with open(attachment_path, "rb") as attachment:
                part = MIMEBase("application", "octet-stream")
                part.set_payload(attachment.read())
                encoders.encode_base64(part)
                part.add_header(
                    "Content-Disposition",
                    f"attachment; filename={os.path.basename(attachment_path)}",
                )
                msg.attach(part)
            attachment_url = f"http://localhost:5000/attachment/{os.path.basename(attachment_path)}"

        raw = base64.urlsafe_b64encode(msg.as_bytes()).decode('ascii')
        message = {'raw': raw}
        sent_message = gmail_service.users().messages().send(userId='me', body=message).execute()
        message_id = sent_message['id']

        if emails_collection.find_one({"email": user_email, "message_id": message_id, "type": "sent"}):
            return jsonify({"status": "success", "message": "Email already sent and stored!"}), 200, {
                'Access-Control-Allow-Origin': '*'
            }

        timestamp = datetime.now().strftime('%Y-%m-%d %H:%M:%S')
        email_data = {
            "email": user_email,
            "recipient": recipient,
            "subject": subject,
            "body": body,
            "timestamp": timestamp,
            "attachment": attachment_url if attachment_url else "No Attachment",
            "sender": user_email,
            "type": "sent",
            "message_id": message_id
        }
        result = emails_collection.insert_one(email_data)
        email_data['_id'] = str(result.inserted_id)
        print(f"Sent email from {user_email} to {recipient} via Gmail API")
        return jsonify({
            "status": "success",
            "message": "Email sent successfully!",
            "email": email_data
        }), 200, {
            'Access-Control-Allow-Origin': '*'
        }
    except Exception as e:
        print(f"Error sending email for {user_email}: {e}")
        return jsonify({"status": "failure", "error": f"Failed to send email: {str(e)}"}), 500, {
            'Access-Control-Allow-Origin': '*'
        }
@app.route('/save_draft', methods=['POST', 'OPTIONS'])
def save_draft():
    if request.method == 'OPTIONS':
        return '', 200, {
            'Access-Control-Allow-Origin': '*',
            'Access-Control-Allow-Methods': 'POST',
            'Access-Control-Allow-Headers': 'Content-Type'
        }
    try:
        # Log raw request body
        raw_data = request.get_data(as_text=True)
        print(f"Raw save_draft request body: {raw_data}")
        
        # Parse JSON with error handling
        try:
            data = request.get_json(force=True, silent=False)
        except ValueError as ve:
            print(f"JSON parsing error: {ve}, raw_data: {raw_data}")
            return jsonify({"status": "failure", "error": "Invalid JSON format"}), 400, {
                'Access-Control-Allow-Origin': '*'
            }
        
        print(f"Parsed save_draft JSON: {data}")
        
        # Validate email
        email = data.get('email')
        if not email or not isinstance(email, str):
            print(f"Invalid or missing email field: {email}")
            return jsonify({"status": "failure", "error": "User email required"}), 400, {
                'Access-Control-Allow-Origin': '*'
            }
        
        # Verify user exists
        user = users_collection.find_one({'email': email})
        if not user:
            print(f"User not found: {email}")
            return jsonify({"status": "failure", "error": "User not found"}), 401, {
                'Access-Control-Allow-Origin': '*'
            }
        
        # Prepare draft data
        draft = {
            'email': email,
            'recipient': data.get('recipient', ''),
            'subject': data.get('subject', ''),
            'body': data.get('body', ''),
            'attachment_name': data.get('attachment_name'),
            'attachment': data.get('attachment'),
            'timestamp': datetime.utcnow().isoformat() + 'Z',
            'type': 'draft'
        }
        
        # Handle existing draft
        draft_id = data.get('_id')
        if draft_id:
            try:
                result = drafts_collection.update_one(
                    {'_id': ObjectId(draft_id), 'email': email},
                    {'$set': draft}
                )
                if result.matched_count == 0:
                    print(f"Draft not found or unauthorized: _id={draft_id}, email={email}")
                    return jsonify({"status": "failure", "error": "Draft not found or unauthorized"}), 404, {
                        'Access-Control-Allow-Origin': '*'
                    }
                draft_id = draft_id
            except ValueError:
                print(f"Invalid draft_id: {draft_id}")
                return jsonify({"status": "failure", "error": "Invalid draft ID"}), 400, {
                    'Access-Control-Allow-Origin': '*'
                }
        else:
            result = drafts_collection.insert_one(draft)
            draft_id = str(result.inserted_id)
        
        print(f"Saved draft for {email}, draft_id: {draft_id}")
        return jsonify({"status": "success", "message": "Draft saved", "draft_id": draft_id}), 200, {
            'Access-Control-Allow-Origin': '*'
        }
    except PyMongoError as pe:
        print(f"MongoDB error in save_draft: {pe}, raw_data: {raw_data}")
        return jsonify({"status": "failure", "error": "Database error"}), 500, {
            'Access-Control-Allow-Origin': '*'
        }
    except Exception as e:
        print(f"Unexpected error in save_draft: {e}, raw_data: {raw_data}")
        return jsonify({"status": "failure", "error": str(e)}), 500, {
            'Access-Control-Allow-Origin': '*'
        }

@app.route('/fetch_drafts', methods=['GET'])
def fetch_drafts():
    try:
        email = request.args.get('email')
        if not email:
            return jsonify({"status": "failure", "error": "Email parameter required"}), 400
        
        user = users_collection.find_one({'email': email})
        if not user:
            return jsonify({"status": "failure", "error": "User not authenticated"}), 401

        drafts = list(drafts_collection.find({'email': email}))
        for draft in drafts:
            draft["_id"] = str(draft["_id"])
        drafts.sort(key=lambda x: x["timestamp"], reverse=True)
        print(f"Fetched {len(drafts)} drafts for {email}")
        return jsonify({"status": "success", "drafts": drafts})
    except Exception as e:
        print(f"Error fetching drafts for {email}: {e}")
        return jsonify({"status": "failure", "error": str(e)}), 500

@app.route('/delete_draft/<string:draft_id>', methods=['DELETE'])
def delete_draft(draft_id):
    try:
        email = request.args.get('email')
        if not email:
            return jsonify({"status": "failure", "error": "Email parameter required"}), 400
        
        user = users_collection.find_one({'email': email})
        if not user:
            return jsonify({"status": "failure", "error": "User not authenticated"}), 401

        result = drafts_collection.delete_one({"_id": ObjectId(draft_id), "email": email})
        if result.deleted_count == 0:
            return jsonify({"status": "failure", "error": "Draft not found or not owned by user"}), 404
        print(f"Deleted draft {draft_id} for {email}")
        return jsonify({"status": "success", "message": "Draft deleted successfully!"})
    except Exception as e:
        print(f"Error deleting draft for {email}: {e}")
        return jsonify({"status": "failure", "error": str(e)}), 500

@app.route('/sent_emails', methods=['GET'])
def get_sent_emails():
    email = request.args.get('email')
    if not email:
        return jsonify({"status": "failure", "error": "Email parameter is required"}), 400, {
            'Access-Control-Allow-Origin': '*'
        }
    try:
        sent_emails = list(emails_collection.find({"email": email, "type": "sent"}))
        for email in sent_emails:
            if "_id" not in email:
                print(f"Warning: Email missing _id for {email.get('subject')}")
                continue
            email["id"] = str(email["_id"])
            del email["_id"]
        print(f"Sent emails for {email}: {[e['id'] for e in sent_emails if 'id' in e]}")
        return jsonify({"status": "success", "emails": sent_emails}), 200, {
            'Access-Control-Allow-Origin': '*'
        }
    except Exception as e:
        print(f"Error fetching sent emails for {email}: {e}")
        return jsonify({"status": "failure", "error": str(e)}), 500, {
            'Access-Control-Allow-Origin': '*'
        }

@app.route('/attachment/<filename>')
def serve_attachment(filename):
    file_path = os.path.join(ATTACHMENT_FOLDER, filename)
    print(f"Serving file from: {file_path}")
    if os.path.exists(file_path):
        mime_type, _ = mimetypes.guess_type(file_path)
        if not mime_type:
            mime_type = "application/octet-stream"
        response = send_from_directory(ATTACHMENT_FOLDER, filename, mimetype=mime_type)
        response.headers["Cache-Control"] = "no-cache, no-store, must-revalidate, max-age=0"
        response.headers["Pragma"] = "no-cache"
        response.headers["Expires"] = "-1"
        return response
    return "File not found", 404

def get_gmail_service(email):
    user = users_collection.find_one({"email": email})
    if not user or 'access_token' not in user:
        raise Exception("User not authenticated or access token missing")
    creds = Credentials(
        token=user['access_token'],
        refresh_token=user.get('refresh_token'),
        token_uri='https://oauth2.googleapis.com/token',
        client_id=os.getenv('GOOGLE_CLIENT_ID'),
        client_secret=os.getenv('GOOGLE_CLIENT_SECRET'),
        scopes=['https://www.googleapis.com/auth/gmail.modify']
    )
    return build('gmail', 'v1', credentials=creds)

@app.route('/move_to_bin', methods=['POST', 'OPTIONS'])
def move_to_bin():
    if request.method == 'OPTIONS':
        return '', 200, {
            'Access-Control-Allow-Origin': '*',
            'Access-Control-Allow-Methods': 'POST',
            'Access-Control-Allow-Headers': 'Content-Type'
        }

    try:
        data = request.get_json()
        email_id = data.get('id')
        email = data.get('email')
        email_type = data.get('type')
        if not email_id or not email or not email_type:
            return jsonify({"status": "failure", "error": "Missing parameters"}), 400, {
                'Access-Control-Allow-Origin': '*'
            }
        
        user = users_collection.find_one({'email': email})
        if not user:
            print(f"User not found: {email}")
            return jsonify({"status": "failure", "error": "User not authenticated"}), 401, {
                'Access-Control-Allow-Origin': '*'
            }
        
        email_data = None
        if email_type == 'inbox':
            try:
                query = {"_id": ObjectId(email_id), "email": email, "type": "inbox"}
            except InvalidId:
                query = {"_id": email_id, "email": email, "type": "inbox"}
            
            email_data = emails_collection.find_one(query)
            if not email_data:
                print(f"Inbox email not found: _id={email_id}, email={email}")
                available_emails = list(emails_collection.find({"email": email, "type": "inbox"}, {"_id": 1, "message_id": 1}))
                print(f"Available inbox emails for {email}: {available_emails}")
                return jsonify({"status": "failure", "error": "Email not found"}), 404, {
                    'Access-Control-Allow-Origin': '*'
                }
            
            message_id = email_data.get('message_id')
            if message_id:
                try:
                    service = get_gmail_service(email)
                    service.users().messages().modify(
                        userId='me',
                        id=message_id,
                        body={'addLabelIds': ['TRASH'], 'removeLabelIds': ['INBOX']}
                    ).execute()
                    print(f"Moved inbox email {email_id} to Gmail trash for {email}")
                except Exception as e:
                    print(f"Failed to update Gmail labels for {email_id}: {e}")
            emails_collection.delete_one(query)
        else:  # sent
            try:
                query = {"_id": ObjectId(email_id), "email": email, "type": "sent"}
            except InvalidId:
                query = {"_id": email_id, "email": email, "type": "sent"}
            
            email_data = emails_collection.find_one(query)
            if not email_data:
                print(f"Sent email not found: _id={email_id}, email={email}")
                available_emails = list(emails_collection.find({"email": email, "type": "sent"}, {"_id": 1, "message_id": 1}))
                print(f"Available sent emails for {email}: {available_emails}")
                return jsonify({"status": "failure", "error": "Email not found"}), 404, {
                    'Access-Control-Allow-Origin': '*'
                }
            emails_collection.delete_one(query)
        
        bin_collection.insert_one({
            "email": email,
            "sender": email_data.get("sender"),
            "subject": email_data.get("subject"),
            "body": email_data.get("body"),
            "timestamp": email_data.get("timestamp"),
            "filtered_body": email_data.get("filtered_body"),
            "message_id": email_data.get("message_id"),
            "type": "bin",
            "original_type": email_type,
            "attachments": email_data.get("attachments", [])
        })
        print(f"Moved {email_type} email {email_id} to bin for {email}")
        return jsonify({"status": "success", "message": "Email moved to bin!"}), 200, {
            'Access-Control-Allow-Origin': '*'
        }
    except Exception as e:
        print(f"Error moving email {email_id} to bin for {email}: {e}")
        return jsonify({"status": "failure", "error": str(e)}), 500, {
            'Access-Control-Allow-Origin': '*'
        }

from bson.errors import InvalidId

@app.route('/delete_email', methods=['POST', 'OPTIONS'])
def delete_email():
    if request.method == 'OPTIONS':
        return '', 200, {
            'Access-Control-Allow-Origin': '*',
            'Access-Control-Allow-Methods': 'POST',
            'Access-Control-Allow-Headers': 'Content-Type'
        }

    try:
        data = request.get_json()
        email_id = data.get('id')
        email = data.get('email')
        source = data.get('source', 'inbox')
        if not email_id or not email:
            return jsonify({"status": "failure", "error": "Email ID and email parameter required"}), 400, {
                'Access-Control-Allow-Origin': '*'
            }
        
        user = users_collection.find_one({'email': email})
        if not user:
            return jsonify({"status": "failure", "error": "User not authenticated"}), 401, {
                'Access-Control-Allow-Origin': '*'
            }

        if source == "sent":
            # Try ObjectId first, then string
            try:
                query = {"_id": ObjectId(email_id), "email": email, "type": "sent"}
            except InvalidId:
                query = {"_id": email_id, "email": email, "type": "sent"}
            
            email_to_delete = emails_collection.find_one(query)
            if not email_to_delete:
                print(f"Sent email with ID {email_id} not found for {email}")
                available_emails = list(emails_collection.find({"email": email, "type": "sent"}, {"_id": 1, "message_id": 1}))
                print(f"Available sent emails for {email}: {available_emails}")
                return jsonify({"status": "failure", "error": "Sent email not found or not owned by user"}), 404, {
                    'Access-Control-Allow-Origin': '*'
                }
            
            emails_collection.delete_one(query)
            print(f"Deleted sent email {email_id} for {email} locally")
            return jsonify({"status": "success", "message": "Email deleted successfully!"}), 200, {
                'Access-Control-Allow-Origin': '*'
            }
        elif source == "inbox":
            inbox_email = emails_collection.find_one({"message_id": email_id, "email": email, "type": "inbox"})
            if not inbox_email:
                print(f"Inbox email with message_id {email_id} not found for {email}")
                return jsonify({"status": "failure", "error": "Inbox email not found"}), 404, {
                    'Access-Control-Allow-Origin': '*'
                }
            service = get_gmail_service(email)
            service.users().messages().trash(userId='me', id=email_id).execute()
            print(f"Moved inbox email {email_id} to Gmail Trash for {email}")
            emails_collection.delete_one({"message_id": email_id, "email": email, "type": "inbox"})
            print(f"Deleted inbox email {email_id} for {email} locally")
            return jsonify({"status": "success", "message": "Email deleted successfully!"}), 200, {
                'Access-Control-Allow-Origin': '*'
            }
        else:
            return jsonify({"status": "failure", "error": "Invalid email source. Use 'sent' or 'inbox'."}), 400, {
                'Access-Control-Allow-Origin': '*'
            }
    except Exception as e:
        print(f"Error deleting email {email_id} for {email}: {e}")
        return jsonify({"status": "failure", "error": str(e)}), 500, {
            'Access-Control-Allow-Origin': '*'
        }



# # /recover_from_bin
# @app.route('/recover_from_bin', methods=['POST', 'OPTIONS'])
# def recover_from_bin():
#     if request.method == 'OPTIONS':
#         return '', 200, {
#             'Access-Control-Allow-Origin': '*',
#             'Access-Control-Allow-Methods': 'POST, OPTIONS',
#             'Access-Control-Allow-Headers': 'Content-Type'
#         }
#     try:
#         data = request.get_json()
#         email_id = data.get('id')
#         email = data.get('email')
#         if not email_id or not email:
#             return jsonify({"status": "failure", "error": "Email ID and email parameter required"}), 400, {
#                 'Access-Control-Allow-Origin': '*'
#             }
        
#         user = users_collection.find_one({'email': email})
#         if not user:
#             print(f"User not found: {email}")
#             return jsonify({"status": "failure", "error": "User not authenticated"}), 401, {
#                 'Access-Control-Allow-Origin': '*'
#             }

#         try:
#             query = {"_id": ObjectId(email_id), "email": email}
#         except InvalidId:
#             query = {"_id": email_id, "email": email}
        
#         bin_email = bin_collection.find_one(query)
#         if not bin_email:
#             print(f"Email not found in bin: {email_id}")
#             return jsonify({"status": "failure", "error": "Email not found in bin"}), 404, {
#                 'Access-Control-Allow-Origin': '*'
#             }

#         collection = inbox_collection if bin_email.get("original_type") == "inbox" else emails_collection
#         bin_email["type"] = bin_email.get("original_type", "sent")
#         del bin_email["original_type"]
#         result = collection.insert_one(bin_email)
#         bin_collection.delete_one(query)
#         print(f"Recovered email {email_id} for {email} to {collection.name}")
#         return jsonify({
#             "status": "success",
#             "message": "Email recovered!",
#             "new_id": str(result.inserted_id)
#         }), 200, {
#             'Access-Control-Allow-Origin': '*'
#         }
#     except Exception as e:
#         print(f"Error recovering email {email_id} for {email}: {e}")
#         return jsonify({"status": "failure", "error": str(e)}), 500, {
#             'Access-Control-Allow-Origin': '*'
#         }

@app.route('/fetch_bin', methods=['GET'])
def fetch_bin():
    email = request.args.get('email')
    if not email:
        return jsonify({"status": "failure", "error": "Email parameter is required"}), 400, {
            'Access-Control-Allow-Origin': '*'
        }
    try:
        bin_emails = list(bin_collection.find({"email": email}))
        for email in bin_emails:
            email["id"] = str(email["_id"])
            del email["_id"]
            if "timestamp" in email and email["timestamp"]:
                try:
                    # Try parsing as ISO 8601 or custom format
                    try:
                        parsed_date = datetime.strptime(email["timestamp"], '%Y-%m-%d %H:%M:%S')
                        email["timestamp"] = parsed_date.replace(tzinfo=pytz.UTC).isoformat()
                    except ValueError:
                        # Try RFC 2822 or other formats
                        parsed_date = parsedate_to_datetime(email["timestamp"])
                        email["timestamp"] = parsed_date.astimezone(pytz.UTC).isoformat()
                except Exception as e:
                    print(f"Invalid timestamp for email {email.get('subject')}: {email['timestamp']}, error: {e}")
                    # Keep original timestamp instead of setting to None
                    email["timestamp"] = email["timestamp"]
        print(f"Fetched {len(bin_emails)} bin emails for {email}")
        return jsonify({"status": "success", "emails": bin_emails}), 200, {
            'Access-Control-Allow-Origin': '*'
        }
    except Exception as e:
        print(f"Error fetching bin emails for {email}: {e}")
        return jsonify({"status": "failure", "error": str(e)}), 500, {
            'Access-Control-Allow-Origin': '*'
        }
    

@app.route('/recover_from_bin', methods=['POST', 'OPTIONS'])
def recover_from_bin():
    if request.method == 'OPTIONS':
        return '', 200, {
            'Access-Control-Allow-Origin': '*',
            'Access-Control-Allow-Methods': 'POST, OPTIONS',
            'Access-Control-Allow-Headers': 'Content-Type'
        }
    try:
        data = request.get_json()
        email_id = data.get('id')
        email = data.get('email')
        print(f"Received recover request: email_id={email_id}, email={email}, type(email_id)={type(email_id)}, collection={bin_collection.name}")
        if not email_id or not email:
            print(f"Missing parameters: email_id={email_id}, email={email}")
            return jsonify({"status": "failure", "error": "Email ID and email parameter required"}), 400, {
                'Access-Control-Allow-Origin': '*'
            }
        
        user = users_collection.find_one({'email': email})
        if not user:
            print(f"User not found: {email}")
            return jsonify({"status": "failure", "error": "User not authenticated"}), 401, {
                'Access-Control-Allow-Origin': '*'
            }

        try:
            query = {"_id": ObjectId(email_id), "email": email, "type": "bin"}
            print(f"Executing query: {query}")
            bin_email = bin_collection.find_one(query)
            if not bin_email:
                print(f"Email not found with combined query: email_id={email_id}, email={email}")
                # Fallback: Query by _id alone
                bin_email = bin_collection.find_one({"_id": ObjectId(email_id)})
                if not bin_email:
                    print(f"Email not found by _id alone: {email_id}")
                    available_emails = list(bin_collection.find({"email": email, "type": "bin"}, {"_id": 1, "email": 1, "type": 1}))
                    print(f"Available bin emails for {email}: {[{'_id': str(e['_id']), 'email': e['email'], 'type': e['type']} for e in available_emails]}")
                    return jsonify({"status": "failure", "error": "Email not found in bin"}), 404, {
                        'Access-Control-Allow-Origin': '*'
                    }
                print(f"Found email by _id alone: {bin_email}")
            
            # Determine target collection
            collection = inbox_collection if bin_email.get("original_type") == "inbox" else emails_collection
            target_type = bin_email.get("original_type", "inbox")  # Default to inbox if original_type missing
            bin_email["type"] = target_type
            # Ensure message_id for inbox emails
            if target_type == "inbox" and "message_id" not in bin_email:
                bin_email["message_id"] = str(uuid.uuid4())  # Generate unique message_id
            if "original_type" in bin_email:
                del bin_email["original_type"]
            if "deleted_at" in bin_email:
                del bin_email["deleted_at"]
            
            # Insert into target collection
            result = collection.insert_one(bin_email)
            print(f"Inserted email into {collection.name} with new _id: {result.inserted_id}")
            
            # Delete from bin
            bin_collection.delete_one({"_id": ObjectId(email_id)})
            print(f"Recovered email {email_id} for {email} to {collection.name} with type={target_type}")
            return jsonify({
                "status": "success",
                "message": "Email recovered successfully!",
                "new_id": str(result.inserted_id)
            }), 200, {
                'Access-Control-Allow-Origin': '*'
            }
        except InvalidId as e:
            print(f"Invalid email_id format: {email_id}, error: {e}")
            return jsonify({"status": "failure", "error": "Invalid email ID format"}), 400, {
                'Access-Control-Allow-Origin': '*'
            }
    except Exception as e:
        print(f"Error recovering email {email_id} for {email}: {e}")
        return jsonify({"status": "failure", "error": str(e)}), 500, {
            'Access-Control-Allow-Origin': '*'
        }



@app.route('/delete_from_bin', methods=['POST', 'OPTIONS'])
def delete_from_bin():
    if request.method == 'OPTIONS':
        return '', 200, {
            'Access-Control-Allow-Origin': '*',
            'Access-Control-Allow-Methods': 'POST, OPTIONS',
            'Access-Control-Allow-Headers': 'Content-Type, Authorization'
        }
    try:
        data = request.get_json()
        email_id = data.get('id')
        email = data.get('email')
        print(f"Received delete request: email_id={email_id}, email={email}, type(email_id)={type(email_id)}")
        if not email_id or not email:
            print(f"Missing parameters: email_id={email_id}, email={email}")
            return jsonify({"status": "failure", "error": "Email ID and email parameter required"}), 400, {
                'Access-Control-Allow-Origin': '*'
            }
        
        # Validate user
        user = users_collection.find_one({'email': email})
        if not user:
            print(f"User not found: {email}")
            return jsonify({"status": "failure", "error": "User not authenticated"}), 401, {
                'Access-Control-Allow-Origin': '*'
            }

        # Validate email_id
        try:
            query = {"_id": ObjectId(email_id), "email": email}
        except InvalidId as e:
            print(f"Invalid email_id format: {email_id}, error: {e}")
            return jsonify({"status": "failure", "error": "Invalid email ID format"}), 400, {
                'Access-Control-Allow-Origin': '*'
            }
        
        # Debug query
        print(f"Executing query: {query}")
        bin_email = bin_collection.find_one(query)
        if not bin_email:
            print(f"Email not found with combined query: email_id={email_id}, email={email}")
            # Fallback: Query by _id alone
            bin_email = bin_collection.find_one({"_id": ObjectId(email_id)})
            if not bin_email:
                print(f"Email not found by _id alone: {email_id}")
                available_emails = list(bin_collection.find({"email": email}, {"_id": 1, "email": 1}))
                print(f"Available bin emails for {email}: {[{'_id': str(e['_id']), 'email': e['email']} for e in available_emails]}")
                return jsonify({"status": "failure", "error": "Email not found in bin"}), 404, {
                    'Access-Control-Allow-Origin': '*'
                }
            print(f"Found email by _id alone: {bin_email}")
        
        bin_collection.delete_one({"_id": ObjectId(email_id)})  # Use _id only for deletion
        print(f"Deleted email {email_id} from bin for {email}")
        return jsonify({"status": "success", "message": "Email deleted permanently!"}), 200, {
            'Access-Control-Allow-Origin': '*'
        }
    except Exception as e:
        print(f"Error deleting email {email_id} from bin for {email}: {e}")
        return jsonify({"status": "failure", "error": str(e)}), 500, {
            'Access-Control-Allow-Origin': '*'
        }

@app.route('/sign_out', methods=['POST'])
def sign_out():
    try:
        data = request.get_json()
        email = data.get('email')
        if not email:
            print("Missing email parameter in sign_out")
            return jsonify({"status": "failure", "error": "Email parameter required"}), 400, {
                'Access-Control-Allow-Origin': '*'
            }
        
        # Invalidate session by clearing access_token and refresh_token
        result = users_collection.update_one(
            {"email": email},
            {"$unset": {"access_token": "", "refresh_token": "", "expires_at": ""}}
        )
        if result.modified_count > 0:
            print(f"Session invalidated for {email}")
            return jsonify({"status": "success", "message": "Signed out successfully"}), 200, {
                'Access-Control-Allow-Origin': '*'
            }
        else:
            print(f"No session found for {email}")
            return jsonify({"status": "failure", "error": "No session found for user"}), 404, {
                'Access-Control-Allow-Origin': '*'
            }
    except Exception as e:
        print(f"Error signing out for {email}: {e}")
        return jsonify({"status": "failure", "error": str(e)}), 500, {
            'Access-Control-Allow-Origin': '*'
        }
        
if __name__ == '__main__':
    app.run(host='0.0.0.0', port=5000, debug=True)  # Run without SSL

