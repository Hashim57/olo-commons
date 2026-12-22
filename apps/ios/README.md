# Olo for iPhone (native)

A SwiftUI app that shares `OloKit` with the Mac app (`apps/macos/OloKit`), so both speak to
helius-olo.io through the same code: the same sessions, the same streamed answers, the same Zeus
verdicts. It replaces the earlier React Native app under the same bundle id, `com.helius.olo`.

## What is in it

- **Olo** (chat): the Mac's conversation on a phone. Swift, Standard and Deep; Sources, Olo brain,
  Private and Challenge me; verdict cards; "Answered by Olo, checked by Zeus"; follow-ups; your
  conversations; sign in by emailed code; the terms sheet before the first question.
- **The character**: Olo, light blue, drawn in SwiftUI (`Shared/OloFace.swift`). It floats over every
  screen of the app, can be dragged anywhere, looks where you drag it, and offers a suggestion that
  fits the screen when tapped. Its mood follows the answer: thinking, pleased, or unsure when part
  of an answer could not be verified.
- **Ask Olo in a second** (Settings, Ask Olo in a second; `SettingsView.swift`): the fastest
  ways in, spelled out because iOS lets no app set them itself. **Action Button**: Settings,
  Action Button, Shortcut, Olo, Quick Ask, and one press from any app or the Lock Screen has Olo
  listening (Back Tap does the same on older iPhones). **Shake to ask**: shake the phone while
  Olo is open, feel a tap, hear "Go ahead, I'm listening." and speak. The empty chat says both.
- **Your calendar in the chat** (`OloKit/DayContext.swift`, unit tested): ask about your own day
  or week ("what's in my calendar today?", "when am I free tomorrow?", "plan my day") and the
  times and titles for that day go with the question from the calendar on the phone, with the
  time now and today's reminders. The question shows "Your calendar, today (21 events)" so you
  can see it was used; when it was not (calendar not allowed, or "Use my calendar when I ask
  about my day" off in Settings), the answer says why. Quick Ask, Talk to Olo and Hey Olo do the
  same. Nothing else from the calendar is sent: no notes, places or people.
- **Voice** (brought over from the earlier iPhone app; pure parts in `OloKit`, unit tested):
  - **Dictation**: the microphone in the composer puts your words in the box as they are
    recognised, for you to read and send.
  - **Quick Ask** (`QuickAsk.swift`): one question, one answer. Tap Olo and speak; 1 s of
    silence sends it; a spoken question is answered aloud; Open in chat continues it.
  - **Talk to Olo** (`TalkToOlo.swift`): a whole conversation by voice. Olo says "Go ahead,
    I'm listening.", reads each answer sentence by sentence while it is written, then listens
    again. Say "stop", "that's all" or "goodbye" to finish; tap Olo to interrupt; "Build me
    a..." starts a build and Olo reads the summary when it is done. The screen stays awake.
  - **Hey Olo** (`HandsFree.swift`, `OloKit/WakePhrase.swift`): off until turned on (the ear
    button in the chat, or Settings, Hands free). While Olo is open, say "Hey Olo" and the
    question. Speech is recognised on the phone and the audio never leaves it; if the phone
    cannot do that for English, Hey Olo stays off and says why. A pause after "Hey Olo" gets
    "Go ahead, I'm listening."; "Hey Olo, let's talk" opens Talk to Olo. Spoken questions ask
    for the Swift tier with no automatic move to a slower model (`VoiceMode.answerTier`), a 1 s
    pause ends the question, and Quick Ask and background answers are read aloud sentence by
    sentence while they are written, not after the whole answer. With "Keep listening
    on the Home Screen" on as well, it carries on while Olo is still running in the
    background and reads the answer aloud.
  - **Shake to ask** (`OloKit/Shake.swift`): on unless turned off. Shake the phone while Olo
    is open: Olo says "Go ahead, I'm listening." and Quick Ask takes the question. When Hey Olo
    has the microphone it takes the question itself, with no hand-over.
  - **Olo's voice** (`Speaking.swift`): answers are read by Olo's own voice (ElevenLabs,
    through helius-olo.io) when signed in and the server has a voice key, in pieces so it
    starts within about a second; this iPhone's best voice for the answer's language reads
    otherwise. The language listened for is chosen in Settings or in Talk to Olo.
  - **Ways in**: `olo://talk`, `olo://ask?listen=1`, the Quick Ask and Talk to Olo
    home-screen actions and shortcuts, and the Ask Olo control (iOS 18) for Control Center,
    the Lock Screen and the Action Button.
- **Today**: reads the calendar and reminders on the phone (EventKit). What is next, the day's
  agenda, free time, the reminders due, and "What Olo has noticed": habits worked out on the device
  from the last four weeks (`OloKit/DayPlan.swift`, unit tested). "Plan my day with Olo" shows
  exactly what will be shared before anything is sent.
- **Outside the app**: a Live Activity puts Olo in the Dynamic Island and on the Lock Screen with
  what is next; a Home Screen widget shows the next event; a morning brief arrives as a
  notification written on the phone; Siri and Shortcuts get "Ask Olo" and "What is my day like".
- **Library**: Memory (approve, forget), Scheduled (create, run now, pause, email me, delete),
  Watching (stop), Artifacts (the page or the code, exports, share link, delete) and Skills
  (create, delete), from the same account as the Mac.
- **Build with Olo**: say what to build and Olo writes the file as a background build on the
  server, with the same progress card as the Mac. The file opens in Olo's editor: coloured as you
  type by OloKit's scanner, "Ask Olo" rewrites it and shows the change line by line before
  anything is replaced (code.edit), "Review" lists what Olo found with each fix one tap away
  (code.review), and "Preview" shows the page an HTML, SVG or React file makes (JavaScript off
  until you turn it on). Files an answer produces open in the same editor. Files are kept on the
  phone and show in the Files app under On My iPhone, Olo, Build.
- **Exports**: a conversation, one answer, an artifact or a file in the editor as PDF, Word
  (.docx), Markdown, plain text or CSV (tables), through the share sheet, plus a share link.
  The .docx is written on the phone by `OloKit/DocumentText.swift` (unit tested): the Mac uses
  AppKit's exporter, which iOS does not have. Like the Mac, there is no PowerPoint or Excel file.
- **Files and projects**: the paperclip attaches PDF, text, Markdown, CSV, JSON, RTF and source
  files from the Files app to a question (read on the phone, trimmed by the Mac's composer).
  Projects keep instructions and reference files; turn on "Ask inside this project" and both go
  with every question.
- **What Zeus knows**: the Zeus graph, drawn from the same layout as the Mac, with each claim's
  evidence and the source reputations.
- **Google Calendar (connectors)**: connect Google and a question about your day also reads
  Google Calendar, read only, times and titles, merged with the phone's calendar without
  duplicates (`OloKit/CalendarConnect.swift`, through `functions/olo-connect` on Olo's own
  Supabase project; docs/GOOGLE_CALENDAR.md). The consent page opens in the browser and returns
  to the app through `olo://connected`. Tokens stay on the server, encrypted. Gmail is not read.
- **Email**: reading is the Google connector above. Writing is a draft: any answer can be
  opened in Mail with the subject, recipients and body filled in (`OloKit/MailDraft.swift`), for
  you to read and send. Olo never sends mail itself.
- **Plans**: Starter and Growth bought through the App Store with StoreKit 2, checked by
  helius-olo.io before the purchase is finished, with Restore Purchases and the renewal terms.
  A plan bought on the web or the Mac works here too, because the plan belongs to the account.
- **Added 10 December 2026** (pure rules in `OloKit/Innovations.swift`, tested in
  `InnovationsTests.swift`):
  - **Fact-check a screenshot or photo, and Point and ask** (`LookAndCheck.swift`): the + button
    in the composer, or the Fact-check my latest screenshot and Point and ask shortcuts (good on
    the Action Button). The text is read on the phone with Vision and shown, editable, before it
    is sent; the picture never leaves the phone.
  - **Live check** (`LiveCheck.swift`): Olo listens to a conversation and checks it a few
    sentences at a time as private questions; a contradicted claim taps the phone and turns Olo
    amber in the Dynamic Island. Nothing is recorded. Stops after 45 minutes.
  - **Prove it and Watch these claims**: under any answer, the ... menu exports an evidence card
    (each claim, its verdict and its sources) as a PDF, and watches the filed claims with Zeus;
    a change shows at the top of the chat when Olo opens.
  - **Brief me before meetings, Fill a gap, Replay my day** (Today tab): a notification ten
    minutes before each meeting, open reminders matched to free time with Block it, and the day
    read aloud in about a minute (or as a 9 pm notification). All made on the phone.
  - **Silent Ask**: a shortcut for the Action Button that opens Quick Ask with the keyboard up
    and never reads aloud.
  - **Answer with a nod** (`HeadNod.swift`): in Talk to Olo, nod or shake your head to answer a
    yes or no question, with AirPods that report head motion.
  - **Private places** (`PrivatePlaces.swift`): Private turns on by itself in places you name.
    Location is read once when Olo comes to the front, while in use, and never sent.
  - **What Olo knows about me** (`WhatOloKnows.swift`, Settings): permissions, when the calendar
    was sent, memories, watched claims, Google Calendar and private places, each with a way to
    take it back.

- **Added 11 December 2026: circles, building together, the Foundation pledge** (OloKit
  `Together.swift`, `TogetherViews.swift`, helius-olo.io v92):
  - **Share your plan** (Settings): a Growth subscriber starts a circle and invites up to 4 people
    with single-use links; members use the plan's messages, the owner sees each member's count.
  - **Build together**: the owner of a conversation invites people (the share menu, or Invite on
    the bar above a shared conversation); everyone sees the whole conversation with names, and new
    messages appear every few seconds. Joining is by link (`olo://join?together=CODE`) or code.
  - **The pledge**: plans and Settings say that 10% of what Helius receives is pledged to the
    Helius Foundation, with a link to the published figures (helius-olo.io/impact).

- **Added 22 December 2026: Olo for dementia and everyday life** (pure rules in `OloKit/DayGuide.swift`,
  tested in `DayGuideTests.swift`; the web has the same rules in olo-web v95, `lib/dayGuide.ts`):
  - **My Day** (`DayGuide.swift`, the first tab): a day guide for someone living with dementia or
    memory loss. Olo greets them by name ("Good morning, Maggie. I am Olo, and I am here to guide you
    through your day."), then says the date and time, who they are, the people who love them (photos
    and a call button), today's calendar and tasks (one tap to tick), the routine step happening now,
    their medicines with "I've taken it", and where home is, all read aloud in Olo's voice. Big Help
    (calls the carer), Take me home (walking directions in Maps) and Where am I (location read once,
    the street named by Apple Maps, never sent to Helius) buttons. "What day is it?", "Who is my
    daughter?", "Did I take my tablets?", "What do I do now?" are answered on the phone; anything else
    goes to Olo. Daily notifications for the routine, medicines and timed tasks.
  - **Set up by a carer, behind Face ID**: "For carers" asks for Face ID (or the passcode) before the
    profile can change; the guide itself opens with Face ID unless the carer turns that off. Face ID
    confirms the iPhone's owner; it cannot tell who a face belongs to, so the guide belongs to the
    person whose iPhone it is. The profile and photos are kept in Olo's own storage with complete file
    protection, and nothing in them is sent to Helius Network. Olo opens on My Day when the carer
    chooses.
  - **The braille pad, felt**: reading drives one continuous Core Haptics vibration whose strength and
    crispness follow the dot under the finger (`OloKit` `BrailleTouch`: a dome, crisp at its rim and
    rounder at its top, nothing between dots), with a click at each dot's rim and a faint tick at each
    new cell, so moving a finger over a word feels like moving it over paper. My Day can be read in
    braille.
  - **Speak for me in Olo's voice**: what is typed or a saved phrase (now a grid of large buttons) is
    said in Olo's ElevenLabs voice through `/api/voice/speak` (the key stays on the server), or the
    iPhone's voice when signed out, offline or turned off.
  - **Keeping people safe** (`OloKit/Safety.swift`, `SafetyViews.swift`): a message about a medical
    emergency happening now, being hurt or threatened, being lost, a scam, or self-harm gets "Maggie,
    are you all right?" under it, with tap-to-call numbers for the country the iPhone is in (when
    location is already allowed; never asked for, never sent) or the country in its settings: the
    emergency number, and crisis, domestic abuse, NHS 111 or Stop Scams 159 lines where Olo is sure of
    them, 112 anywhere else. A lost person with My Day gets their carer first. Answers are never blocked.
  - **By name**: "What should Olo call you?" in Settings (filled from My Day); the empty chat greets by
    name in Olo's language; the name (never with a private chat) and the iPhone's region go with each
    question so answers use the name where it fits and fit the country (olo-web v95).
  - **My Day in the person's language**: the guide, its date and its reminders follow Olo's language
    (the iPhone's by default): English, Spanish, French, German, Portuguese or Italian, English
    otherwise. The app's buttons and labels are still in English.
  - **Zeus beside Olo**: the chat's title shows "Olo" with a Zeus badge for the version checking answers
    (`zeus.status`, olo-web v95), and a tap opens what Zeus does and its measured scores.
  - **Screenshot mode** (Debug builds only, `-OloScreenshot guide|guide-more|braille|speak|today`) and
    `.github/workflows/app-screenshots.yml`, which takes the App Store pictures on GitHub's Mac
    runners and commits them to `apps/screenshots/`.

## What iOS does not allow, and what is used instead

- An app cannot draw over other apps. Olo outside the app is the Live Activity, the widget,
  notifications and Siri.
- There is no way to read Apple Mail. Olo reads mail through a connected Google account
  instead, and hands drafts to Mail for you to send. Other mail providers are not connected yet.
- An app cannot listen for a wake word or feel a shake once it has been closed, or on the Lock
  Screen. Hey Olo and shake to ask work while Olo is open (and, if you turn it on, while it is
  still running in the background, with the orange microphone dot showing). Outside the app
  the shortcuts and the Ask Olo control do the job.
- An app cannot read other apps' data. "Learning the schedule" means the calendar and reminders
  the person allows.
- An app cannot see another app's screen, so fact-checking works on a screenshot or a photo you
  hand it. The Action Button cannot tell a hold from a press, so Silent Ask is its own shortcut.
  A Live Activity cannot be woken on a schedule without a push server, so meeting briefs are
  notifications.

## Smaller than the Mac, on purpose or for now

- The editor works on one file at a time in the app's own folder. There is no folder tree, no
  tabs, no suggestions at the cursor as you type, no automatic review while typing and no
  "Fix as I save": the phone asks for a review or a change when you press the button.
- No browser and Run view and no Olo brain orbs.
- Voice, compared with the earlier iPhone app: Quick Ask uses the chat's Olo brain and Sources
  switches rather than a switch of its own, and does not answer from the offline Commons copy.
  Nothing in the voice code has been run on a phone yet: it compiles and its pure parts are
  tested, but the microphone, the wake phrase, the shake and the audio session need a real
  iPhone to try.
- Word files (.docx, .doc) cannot be attached, because iOS has no reader for them; PDF and
  text can.
- Only Google is offered as a connector, as on the Mac, and only when the server has Google
  set up.

See `apps/macos/PARITY.md` for the Mac's full list.

## Before the plans can be bought

The two subscriptions must exist in App Store Connect under the app `com.helius.olo`, with
exactly these product ids, which helius-olo.io already maps to Starter and Growth
(`server/applePurchases.ts` in olo-web):

- `com.helius.olo.starter.monthly` (Olo Starter, 500 messages a month, 10 analyses)
- `com.helius.olo.growth.monthly` (Olo Growth, 5,000 messages a month, 100 analyses)

Put both in one subscription group, one month each, with your prices. If they already exist
from the earlier iPhone app, nothing needs creating. Until they are approved, or when the App
Store returns nothing, the plans sheet says so and offers Try again; everything else works.
The server must also have its App Store keys set (it reports this through
`billing.applePurchasesAvailable`); the Mac app already depends on the same setting.

## Build it in Xcode

1. On a Mac with Xcode 16 or later: `brew install xcodegen`, then in `apps/ios` run `xcodegen generate` and open `Olo.xcodeproj`.
2. Select the Olo target, Signing and Capabilities, and choose your team. Do the same for the OloWidgets target. Xcode creates the app group `group.com.helius.olo` for both.
3. Choose your iPhone as the destination and press Run. The Dynamic Island and the Lock Screen need a real iPhone; the rest runs in the simulator.
4. To submit: Product, Archive, then Distribute App. The version is 2.0.0 (1); it must be higher than the last build of the earlier app.

The app declares the audio background mode, for "Keep listening on the Home Screen" only. If
App Review objects to it, remove the `UIBackgroundModes` line from `project.yml` and the switch
in Settings; everything else in voice works without it.

Before submitting, update the App Privacy answers in App Store Connect: the app reads calendar and
reminders on the device (My Day's profile, photos and medicines stay on the device too, and need no new
data type), and shares calendar titles and times with Helius Network only when the
person presses "Send to Olo" on the Plan my day sheet.
Files attached to a question and code sent for review or rewriting go to Helius Network to be
answered; a connected Google account is read by the server, never by the phone.

## Checks

Every push runs `.github/workflows/ios-app.yml`: OloKit's unit tests, then an unsigned build of the
app and its widget extension for the iPhone simulator. The app cannot be compiled on Linux.
