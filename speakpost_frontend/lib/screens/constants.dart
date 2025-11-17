// constants.dart
// const String BASE_URL = "http://10.10.103.107"; 
// const String BASE_URL = "http://192.168.43.170";
// const String BASE_URL = "https://127.0.0.1:5000";

const String BASE_URL = "http://localhost:5000";

// 192.168.43.170
// const String BASE_URL = "https://192.168.0.225:5000"; 
// const String BASE_URL = "http://10.10.103.56:5000"; //MRD
// const String BASE_URL = "http://10.10.101.107:5000"; //Event2


// API Endpoints
const String FETCH_INBOX_ENDPOINT = "$BASE_URL/fetch_inbox";
const String FETCH_SENT_ENDPOINT = "$BASE_URL/sent_emails";
const String FETCH_BIN_ENDPOINT = "$BASE_URL/fetch_bin";
const String DELETE_EMAIL_ENDPOINT = "$BASE_URL/delete_email";
const String RESTORE_EMAIL_ENDPOINT = "$BASE_URL/restore_email"; 
const String SEND_EMAIL_ENDPOINT = "$BASE_URL/send_email";
const String MOVE_BIN_ENDPOINT = "$BASE_URL/move_to_bin";
const String FETCH_DRAFT_ENDPOINT = "$BASE_URL/fetch_drafts";
const String SAVE_DRAFT_ENDPOINT = "$BASE_URL/save_draft";
const String DELETE_DRAFT_ENDPOINT = "$BASE_URL/delete_draft";
const String DELETE_BIN_ENDPOINT = "$BASE_URL/delete_from_bin";
const String RECOVER_BIN_ENDPOINT = "$BASE_URL/recover_from_bin";
const String TRANSCRIBE_DEEPGRAM_ENDPOINT = "$BASE_URL/transcribe_audio_deepgram";
const String DELETE_INBOX_ENDPOINT = '$BASE_URL/delete_email/<email_id>?source=inbox';
const String MOVE_TO_BIN_ENDPOINT = '$BASE_URL/move_to_bin';



