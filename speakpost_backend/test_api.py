import requests

# Test /send_email
url = "http://127.0.0.1:5000/send_email"
data = {
    "recipient": "test@example.com",
    "subject": "Test Email",
    "body": "This is a test email sent via the SpeakPost API.",
    "attachment_path": None
}

response = requests.post(url, json=data)
print("Response from /send_email:", response.json())
