import smtplib
from email.mime.multipart import MIMEMultipart
from email.mime.text import MIMEText
from email.mime.base import MIMEBase
from email import encoders
from datetime import datetime
import os
from pymongo import MongoClient

# SMTP Configuration
SMTP_SERVER = "smtp.gmail.com"
SMTP_PORT = 587
EMAIL_ADDRESS = "varshahegde34@gmail.com"
EMAIL_PASSWORD = "qdhs lgve licn sgmz"

# MongoDB Configuration
MONGO_URI = "mongodb://localhost:27017/"
client = MongoClient(MONGO_URI)
db = client["speakpost"]  # Database name
emails_collection = db["emails"]  # Collection for storing sent emails


def send_email(to_email, subject, body, attachment_path=None):
    try:
        # Create the email structure
        msg = MIMEMultipart()
        msg['From'] = EMAIL_ADDRESS
        msg['To'] = to_email
        msg['Subject'] = subject
        msg.attach(MIMEText(body, 'plain'))

        # Add attachment if provided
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
            print(f"Attachment added: {os.path.basename(attachment_path)}")
        else:
            print("No attachment provided or file does not exist.")

        # Connect to the SMTP server
        with smtplib.SMTP(SMTP_SERVER, SMTP_PORT) as server:
            server.starttls()
            server.login(EMAIL_ADDRESS, EMAIL_PASSWORD)
            server.send_message(msg)

        # Log the timestamp
        timestamp = datetime.now().strftime('%Y-%m-%d %H:%M:%S')
        print(f"✅ Email sent successfully to {to_email} at {timestamp}!")

        # Save the email to MongoDB
        email_data = {
            "recipient": to_email,
            "subject": subject,
            "body": body,
            "attachment": os.path.basename(attachment_path) if attachment_path else "No Attachment",
            "timestamp": timestamp,
        }
        emails_collection.insert_one(email_data)
        print("✅ Email logged in MongoDB.")

        return {"status": "success", "timestamp": timestamp}

    except smtplib.SMTPAuthenticationError:
        print("❌ SMTP Authentication Error: Check your email credentials.")
        return {"status": "failure", "error": "SMTP Authentication Error"}
    except FileNotFoundError as fnf_error:
        print(f"❌ File Not Found: {fnf_error}")
        return {"status": "failure", "error": str(fnf_error)}
    except Exception as e:
        print(f"❌ Failed to send email: {e}")
        return {"status": "failure", "error": str(e)}
