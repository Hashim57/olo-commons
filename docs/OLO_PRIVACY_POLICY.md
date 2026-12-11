# Olo privacy policy (text for helius-olo.io/privacy)

The live page at https://helius-olo.io/privacy is served by the helius-olo.io site, which is not in this
repository. This is its full text as of 14 November 2026 with the calendar and Google Calendar changes of
10 December 2026 added (marked NEW). Paste it into that page and publish it before the iPhone and Mac
builds that send the calendar reach anyone, and before Google reviews the OAuth consent screen (Google
checks that the policy names the data and the Limited Use statement).

---

BACK TO OLO

# Privacy policy

LAST UPDATED 10 DECEMBER 2026

Olo is operated by Helius Network Ltd, a company registered in England and Wales. This policy explains what the service collects, why, and what you can do about it. It describes how the product actually works rather than covering every hypothetical.

## What we collect

**CONVERSATIONS**

The messages you send and the answers Olo returns are stored so your threads are there when you come back. Folders, tags and ratings are stored alongside them.

**ACCOUNT DETAILS**

If you create an account we store your email address. There is no password: signing in uses a one-time code sent to that address.

**USAGE COUNTS**

A count of messages sent and analysis runs started, so plan limits can be applied.

**A NETWORK FINGERPRINT, HASHED**

Free messages are limited per network origin to stop the free tier being reset endlessly. Your IP address is hashed with a secret key before it is stored and cannot be recovered from that hash. It is never stored in readable form, and this does not apply once you have an account.

**UPLOADED DOCUMENTS**

Files you attach are stored so Olo can refer to them.

**YOUR CALENDAR, WHEN YOU ASK ABOUT YOUR DAY (NEW)**

The Olo apps for iPhone and Mac can read the calendar on your device once you allow it. They read it on the device to show your day, find free time and notice your routine; that stays on the device. When you ask Olo about your own day, week or schedule ("what's in my calendar today?", "when am I free tomorrow?", "plan my day"), the start and end times and titles of the events for the day or days you asked about, the current time, and, on iPhone, the titles of reminders due today are sent with your question so Olo can answer it. Nothing else from your calendar is sent: no notes or descriptions, no places, no guests or attendees, no links. Your question shows that your calendar was used. Like the rest of the message, it is stored with the conversation, unless you use a private chat. You can turn this off at any time with "Use my calendar when I ask about my day" in Settings, and you can withdraw calendar access in your device's settings.

**GOOGLE CALENDAR, IF YOU CONNECT IT (NEW)**

You can connect a Google account in Settings, Connectors, so Olo can also read your Google Calendar when you ask about your day. Olo asks Google only for read-only access to your calendar (and your Google email address, to show which account is connected). It cannot change, add or delete anything in your calendar, and it does not ask for Gmail, Drive or contacts.

When you connect, we store: the email address of the Google account, the permissions Google granted, and a refresh token that lets Olo ask Google for your events. The refresh token is encrypted before it is stored, with a key kept apart from the database. The connection is stored under a one-way hash of your Olo account, not your Olo email. We store a count of requests per account for an hour so the service cannot be overloaded; those counts are deleted after two days.

Your events are read from Google only when you ask about your day, only for the days asked about (at most eight days at a time), and only their start and end times and titles. Events are not stored by us apart from inside the message they were sent with, as described above. Disconnecting deletes the stored connection and asks Google to revoke the access at once; you can also remove Olo's access at myaccount.google.com/permissions.

Olo's use and transfer of information received from Google APIs will adhere to the Google API Services User Data Policy, including the Limited Use requirements. In particular, information from your Google Calendar is used only to answer your questions about your day, is never sold, never used for advertising, never read by people at Helius Network except where you ask us to for support, where it is needed for security, or where the law requires it, and is never used to train AI models, including Zeus, whatever your training setting.

**LOCAL BROWSER STORAGE**

Your session token, preferences, export history, queued offline prompts and any downloaded on-device model live in your browser. We cannot read them; clearing site data removes them.

**SUPPORT MESSAGES**

If you use the support form, we receive what you write and your email address.

## Training, and your choice about it

Olo is a paid product. Questions, answers and the flags you send are used to improve Olo and to train Zeus, Olo's open-source verifier, only if you have ticked "Use my conversations to improve Olo and train Zeus". The box is unticked when you sign in and can be changed at any time in Preferences. Without it, your conversations are not used for training. A flag you send from a verdict card is a deliberate report and is always sent; it is reviewed and may become a Zeus training case.

Memory, uploaded files, projects and calendar details (from your device or from Google Calendar) are never used for training, whatever the setting. The model providers below are used through their API tiers, which are not used for training by them.

## What we do not do

We do not sell your data. Olo does not show advertising. Unless you agree to the advert measurement described next, we do not use tracking or advertising cookies, and the only thing stored in your browser is what the app needs to function.

## Measuring our own adverts, only if you agree

We advertise Olo on ChatGPT. If you arrive from one of those adverts, a notice asks whether we may measure the visit. If you say no, or arrive any other way, nothing is loaded and nothing is stored. If you say yes, OpenAI's measurement script loads from bzrcdn.openai.com, sets two cookies on this site (__oppref, kept for 30 days, which holds the advert reference, and __obref, kept for up to a year, a random reference for this browser), and is told two things: that the page was viewed, and that a first question was asked. It is never told what you asked, what Olo answered, who you are, or anything from a private chat.

## Share links

A share link opens one file or page for anyone who has the link. Share links are never indexed by search engines: the server tells them not to index or archive those pages. You can revoke a share link at any time from the Workspace panel, after which it stops working for everyone.

## Circles and building together

If you join someone's circle (a Growth plan shared with up to four people), the owner of the circle sees your email address and how many messages you sent in the last 30 days, and the other members see your email address. Your messages and conversations stay yours; they are not shown to the circle. You can leave a circle at any time in the app.

If you build together in a shared conversation, everyone in it reads the whole conversation and sees the first part of each person's email address beside what they wrote. The owner can remove people and anyone can leave. Answers in a shared conversation never use anyone's memories, connected accounts (mail and calendar) or project files, and nothing in it is added to anyone's memory.

## Who else sees your data

**ANTHROPIC (OR OPENAI)**

Your messages, including any calendar details sent with a question, are sent to the model provider to generate an answer. Which provider applies depends on how this deployment is configured.

**GOOGLE (NEW)**

Only if you connect Google Calendar: Olo's server asks Google for your events when you ask about your day, using the access you granted. Google's own privacy policy covers what Google does.

**SUPABASE**

Hosts the database holding conversations, accounts, memory and documents, and runs the service that connects Google Calendar (where the encrypted connection is stored).

**NETLIFY**

Serves the site and runs the API. Support form submissions are stored here.

**WHERE IT IS STORED**

Your data is stored with Supabase and Netlify.

**STRIPE**

Handles payment if you subscribe. Card details go to Stripe directly and never reach our servers.

## On-device mode

The web app can download a model that runs entirely in your browser. When you use it, your question and the answer never leave your device and are not sent to any model provider. The trade-off is that a local model cannot search or verify anything, so those answers are labelled as unverified. You choose whether to download it, and you can delete it at any time.

## How long we keep it

Conversations are kept until you delete them. Deleting a thread, or using Clear History, removes it and its messages from the database at once, and it is gone from backups within 30 days. Memory can be deleted one entry at a time or all at once from the Memory page. Account records are kept while the account exists. A Google Calendar connection is kept until you disconnect it or delete your account, and is deleted at once when you do. Request counts for Google Calendar are deleted after two days. Hashed network counters roll over on a 30 day window. Payment records are kept as long as tax and accounting law requires.

## Your rights

Under UK GDPR you can ask for a copy of your data, ask us to correct or delete it, object to how it is used, or ask for it in a portable format. Some of this you can do yourself: Preferences has "Export all conversations (JSON)", the Memory page has "Export memory (JSON)", the export tools produce a copy as text, PDF or a ZIP archive, Clear History deletes them, and Settings, Connectors disconnects Google Calendar.

For anything else, use the support form or email privacy@heliusnetwork.com. If you are not satisfied with our response you can complain to the Information Commissioner's Office at ico.org.uk.

## Children

Olo is not intended for children under 13, and we do not knowingly collect their data. If you believe a child has given us information, contact us and we will remove it.

## Changes

If this policy changes materially we will update the date above and, where the change affects you meaningfully, tell you in the app.

## Contact

Helius Network Ltd, registered in England and Wales.
privacy@heliusnetwork.com
