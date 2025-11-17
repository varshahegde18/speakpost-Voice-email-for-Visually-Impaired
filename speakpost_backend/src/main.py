from email_sender import send_email
from database import create_table, insert_sent_email, fetch_all_emails
from voice_commands import capture_speech, validate_email
from datetime import datetime

# Initialize the database table
create_table()

def compose_and_send_email():
    print("\n--- Voice-Based Email Composition ---")
    
    # Step 1: Capture and validate recipient
    print("Who is the recipient?")
    raw_recipient = capture_speech()
    recipient = validate_email(raw_recipient)
    if not recipient:
        print("❌ Email composition failed due to invalid recipient email.")
        return

    # Step 2: Capture subject and body
    print("What is the subject?")
    subject = capture_speech()
    print("What should the email say?")
    body = capture_speech()
    
    if not subject or not body:
        print("❌ Email composition failed due to missing subject or body.")
        return

    print("What is the file path of the attachment?")
    attachment_path = capture_speech()

    # Step 3: Send email and store details
    print("\nSending email...")
    result = send_email(recipient, subject, body)
    if result["status"] == "success":
        timestamp = result["timestamp"]
        insert_sent_email(recipient, subject, body, timestamp)
        print(f"✅ Email sent to {recipient} and saved in the database.")
    else:
        print(f"❌ Failed to send email: {result['error']}")

def display_sent_emails():
    print("\n--- Sent Emails ---")
    emails = fetch_all_emails()
    if not emails:
        print("No sent emails found.")
    else:
        for email in emails:
            print(f"\nID: {email[0]}\nRecipient: {email[1]}\nSubject: {email[2]}\nBody: {email[3]}\nTimestamp: {email[4]}")

if __name__ == "__main__":
    while True:
        print("\n--- SpeakPost Menu ---")
        print("1. Compose and Send Email")
        print("2. View Sent Emails")
        print("3. Exit")
        choice = input("Enter your choice: ")
        
        if choice == "1":
            compose_and_send_email()
        elif choice == "2":
            display_sent_emails()
        elif choice == "3":
            print("Goodbye!")
            break
        else:
            print("Invalid choice. Please try again.")
