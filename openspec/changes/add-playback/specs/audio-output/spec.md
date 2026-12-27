# Spec Delta

## Purpose

Defines where Golpo's audio can play and how the listener sees and chooses it: the phone speaker, wired and Bluetooth headphones, AirPlay speakers (iOS) and Cast speakers (Android only). It covers the output indicator, the "Play on" picker, switching and automatic route changes, remote playback to Cast and AirPlay, local file serving for Cast, permissions, errors and accessibility.

## ADDED Requirements

### Requirement: Supported outputs
The system SHALL play audio on the phone speaker, wired headphones (headphone jack, USB-C or Lightning), any connected Bluetooth audio device including AirPods, AirPlay speakers on iOS and iPadOS, and Cast speakers on Android only. Every output SHALL have a kind: phone, headphones, Bluetooth or speaker.

#### Scenario: Wired headphones
- **GIVEN** USB-C headphones are plugged in
- **WHEN** a book plays
- **THEN** audio comes from the headphones and the output kind is headphones

#### Scenario: AirPods
- **GIVEN** AirPods are connected
- **WHEN** a book plays
- **THEN** audio comes from the AirPods and the output kind is Bluetooth

#### Scenario: AirPlay on Android
- **GIVEN** the app runs on Android
- **WHEN** the picker lists outputs
- **THEN** no AirPlay output is offered

### Requirement: Output indicator
The system SHALL show the current output as an icon for its kind (phone, headphones, Bluetooth, speaker) and never as text alone. The Output control in the full-screen player, the landscape player, the mini player where space allows and the Android media notification SHALL show that icon. The iOS lock screen cannot show it. The accessible label SHALL name the device and kind.

#### Scenario: Icon for the current kind
- **GIVEN** audio plays on a Bluetooth device named "AirPods Pro"
- **WHEN** the full-screen player is shown
- **THEN** the Output control shows the Bluetooth icon

#### Scenario: Accessible label
- **GIVEN** a screen reader is on and audio plays on "AirPods Pro"
- **WHEN** focus moves to the Output control
- **THEN** it reads "Output: AirPods Pro, Bluetooth"

#### Scenario: Mini player space
- **GIVEN** the mini player is too narrow for the icon beside its controls
- **WHEN** it is shown
- **THEN** the icon is omitted and play/pause stays at least 44 by 44 points

#### Scenario: Android notification
- **GIVEN** Android and audio plays on a Cast speaker named "Kitchen"
- **WHEN** the media notification is shown
- **THEN** it shows the speaker icon and not text alone

#### Scenario: iOS lock screen
- **GIVEN** iOS and audio plays on a Bluetooth device
- **WHEN** the lock screen card is shown
- **THEN** it shows no output icon and the player still shows it

#### Scenario: Output changes
- **GIVEN** audio plays on the phone speaker
- **WHEN** wired headphones become the output
- **THEN** every indicator shows the headphones icon

### Requirement: Play on picker
The Output control SHALL open a "Play on" picker with a volume control. On Android it lists the available outputs, each with icon, name and kind, marking the current one, live as devices appear and disappear. On iOS it lists the current route and "This phone", plus a button that opens the system route picker (AirPlay and Bluetooth); it never lists Cast devices.

#### Scenario: Open the picker on Android
- **GIVEN** Android with the phone, AirPods and a Cast speaker "Kitchen" available
- **WHEN** the user taps the Output control
- **THEN** "Play on" lists each with icon, name and kind and marks the current one

#### Scenario: Open the picker on iOS
- **GIVEN** iOS playing on AirPods with a Cast speaker "Kitchen" available
- **WHEN** the user taps the Output control
- **THEN** "Play on" lists AirPods as current, "This phone" and a button that opens the system picker, and no row for "Kitchen"

#### Scenario: Device appears on Android
- **GIVEN** Android and the picker is open
- **WHEN** a wired headset is plugged in
- **THEN** a headphones row appears without reopening

#### Scenario: Current route changes on iOS
- **GIVEN** iOS and the picker is open
- **WHEN** wired headphones are plugged in
- **THEN** the current row changes to headphones

#### Scenario: Device disappears
- **GIVEN** the picker lists "Kitchen"
- **WHEN** the speaker goes offline
- **THEN** its row is removed and the rest stay

#### Scenario: Volume in the picker
- **GIVEN** the picker is open
- **WHEN** the user moves the volume control
- **THEN** the volume of the current output changes

### Requirement: Platform route selection
The system SHALL use what each platform allows to select an output. On iOS, Bluetooth and AirPlay selection SHALL go through the system route picker, which Golpo presents for those outputs, and Golpo SHALL show its own rows only for the current route and this phone. Cast is not offered on iOS: Golpo SHALL NOT search for Cast devices there, list one or ask for local network access. On Android the system output switcher or MediaRouter SHALL be used.

#### Scenario: iOS Bluetooth
- **GIVEN** the app runs on iOS
- **WHEN** the user chooses to change to a Bluetooth or AirPlay output
- **THEN** the system route picker is presented and Golpo shows no row of its own for them

#### Scenario: iOS never offers Cast
- **GIVEN** the app runs on iOS and a Cast speaker is found
- **WHEN** the picker is open
- **THEN** Golpo lists no Cast row, starts no search for Cast devices and asks for no local network access

#### Scenario: Android switch
- **GIVEN** the app runs on Android and a Bluetooth device is connected
- **WHEN** the user picks it in "Play on"
- **THEN** audio moves to it through the system output switcher or MediaRouter

#### Scenario: Android switch back to the device speaker
- **GIVEN** the app runs on Android and a Bluetooth output is current
- **WHEN** the user chooses the row for this device in "Play on"
- **THEN** playback moves to the device's speaker, continues from the same position without pausing, and the Output control shows the phone kind

#### Scenario: Older Android
- **GIVEN** the platform cannot route programmatically to the chosen device
- **WHEN** the user picks it
- **THEN** the system output switcher opens

### Requirement: Switching outputs during playback
The system SHALL keep the book position and speed when the output changes during playback, with at most a brief pause, and SHALL keep the play or pause state unless the change is a disconnect.

#### Scenario: Speaker to AirPods
- **GIVEN** a book plays at 1.5× at 12:00 on the speaker
- **WHEN** the user switches to AirPods
- **THEN** playback continues from about 12:00 at 1.5× after a pause of at most one second

#### Scenario: Switch while paused
- **GIVEN** playback is paused
- **WHEN** the user switches output
- **THEN** it stays paused at the same position

### Requirement: Automatic route changes
The system SHALL move audio to a Bluetooth or wired device that connects, as the platform normally does, and SHALL pause when the current device disconnects. It SHALL NOT start playing through the phone speaker when the current output disconnects.

#### Scenario: Headphones connect
- **GIVEN** a book plays on the speaker
- **WHEN** the user connects Bluetooth headphones that the platform routes to
- **THEN** audio moves to them and the indicator updates

#### Scenario: Current device disconnects
- **GIVEN** a book plays on Bluetooth earbuds
- **WHEN** they disconnect
- **THEN** playback pauses and nothing plays on the speaker

#### Scenario: Cast speaker lost
- **GIVEN** a book plays on a Cast speaker
- **WHEN** the speaker is unplugged
- **THEN** playback pauses on the phone at the last position and the picker shows the phone as current

### Requirement: Remote playback
The system SHALL let the user play on a Cast speaker (Android) or an AirPlay speaker (iOS) while Golpo stays the controller. A Cast receiver SHALL play the audio itself, and AirPlay SHALL carry the phone's audio through the system route. Starting remote playback SHALL keep the position and speed.

#### Scenario: Start on a Cast speaker
- **GIVEN** a book plays on the phone at 20:00
- **WHEN** the user picks Cast speaker "Kitchen"
- **THEN** "Kitchen" plays from about 20:00 and the phone is silent

#### Scenario: Start on AirPlay
- **GIVEN** a book plays on an iPhone
- **WHEN** the user picks an AirPlay speaker in the system picker
- **THEN** the speaker plays and Golpo shows it as the current output

#### Scenario: Controller stays on Android
- **GIVEN** Android and a book plays on "Kitchen"
- **WHEN** the app is backgrounded
- **THEN** playback continues and the controls stay available

#### Scenario: AirPlay stays in the background on iOS
- **GIVEN** iOS and a book plays on an AirPlay speaker
- **WHEN** the app is backgrounded
- **THEN** playback continues

### Requirement: Controls on remote outputs
The system SHALL keep play, pause, seek, skip intervals, chapter navigation, speed, the sleep timer, bookmarks and the lock-screen and notification controls working on remote outputs, and SHALL keep saving the position. Where the receiver lacks speed support the speed control SHALL show the speed the receiver reports.

#### Scenario: Seek on Cast
- **GIVEN** a book plays on "Kitchen"
- **WHEN** the user drags the scrubber to 30:00
- **THEN** "Kitchen" plays from 30:00

#### Scenario: Position saved remotely
- **GIVEN** a book plays on "Kitchen" for 10 seconds
- **WHEN** the phone process is killed
- **THEN** the saved position is at most 5 seconds behind

#### Scenario: Speed within receiver support
- **GIVEN** the receiver supports speed
- **WHEN** the user picks 1.5×
- **THEN** the receiver plays at 1.5×

#### Scenario: Speed fallback
- **GIVEN** the receiver clamps or ignores speed
- **WHEN** the user picks 3×
- **THEN** the control shows the reported speed with the note "Limited by this device" and the chosen speed returns on the phone

#### Scenario: Bookmark and lock screen
- **GIVEN** a book plays on "Kitchen"
- **WHEN** the user adds a bookmark and pauses from the lock screen
- **THEN** the bookmark is stored at the remote position and "Kitchen" pauses

### Requirement: Remote volume and reconnection
The system SHALL make the volume control and hardware volume buttons change the remote device's volume while a remote output is current, and SHALL reconnect to the same device after a network drop.

#### Scenario: Volume buttons
- **GIVEN** a book plays on "Kitchen"
- **WHEN** the user presses the phone volume up button
- **THEN** the volume of "Kitchen" rises and the phone's media volume does not change

#### Scenario: Network drop
- **GIVEN** a book plays on "Kitchen"
- **WHEN** Wi-Fi drops for 10 seconds and returns
- **THEN** Golpo shows "Reconnecting" and then resumes control of the same session

#### Scenario: Reconnect fails
- **GIVEN** Golpo cannot reach "Kitchen" for 30 seconds
- **WHEN** the time passes
- **THEN** playback ends on the phone, paused at the last position, with an explanation

### Requirement: Ending a remote session
The system SHALL return playback to the phone, paused at the same position, when the user ends the remote session or picks another output.

#### Scenario: Disconnect from Cast
- **GIVEN** a book plays on "Kitchen" at 45:10
- **WHEN** the user chooses "This phone" in the picker
- **THEN** the receiver stops and the phone is current, paused at about 45:10

#### Scenario: Receiver stopped elsewhere
- **GIVEN** another app takes over "Kitchen"
- **WHEN** the session ends
- **THEN** Golpo shows the phone as the output, paused at the last position

### Requirement: Serving local files to Cast
The system SHALL serve local files, including decrypted downloads, to a Cast receiver only over the local network from the phone, with range requests, a per-session unguessable URL, and no exposure beyond the session. It SHALL serve only the file the receiver plays (one file at a time, each under its own unguessable address, the earlier one stopping at once when the next opens), serve nothing before a book is cast, refuse requests from other hosts and stop serving, closing its port, when the session ends. When the phone leaves the network the receiver is paused at the last position, and when it is back the book plays again under a new address unless the listener paused it meanwhile.

#### Scenario: Unguessable URL
- **GIVEN** a local book is cast
- **WHEN** a request uses a path without the session token
- **THEN** the server returns a not-found response

#### Scenario: Session ends
- **GIVEN** a book was cast and the session ended
- **WHEN** the old URL is requested
- **THEN** the request is refused and no listener remains

#### Scenario: Only the file being played
- **GIVEN** a book of two files is cast and its first file plays on "Kitchen"
- **WHEN** the book moves on to the second file
- **THEN** only the second file can be fetched and the address of the first no longer works

#### Scenario: Phone leaves Wi-Fi
- **GIVEN** a local book plays on "Kitchen"
- **WHEN** the phone leaves the Wi-Fi network
- **THEN** playback pauses with the message "Phone is no longer on the same network" and resumes on rejoining

#### Scenario: Unsupported format
- **GIVEN** a file format the receiver cannot play
- **WHEN** the user picks that receiver
- **THEN** it is not started, the book stays on the phone and the message names the format

### Requirement: Local-only audio effects
The system SHALL apply smart rewind on every output, apply volume boost and other local-only audio effects only where the phone decodes the audio (phone, wired, Bluetooth, AirPlay), and on Cast leave them off with a visible note.

#### Scenario: Smart rewind on Cast
- **GIVEN** playback paused 2 hours on "Kitchen" at 10:00
- **WHEN** the user resumes
- **THEN** playback restarts at 9:30

#### Scenario: Boost on Cast
- **GIVEN** volume boost is on and "Kitchen" is current
- **WHEN** the book plays
- **THEN** no boost is applied, the setting stays on and the picker notes "Boost unavailable on this output"

#### Scenario: Boost on AirPlay
- **GIVEN** volume boost is on and an AirPlay speaker is current
- **WHEN** the book plays
- **THEN** boost is applied

### Requirement: Remember the last output
The system SHALL remember the last output used for each kind on Android and SHALL offer it first in the picker. On iOS the system route picker keeps its own memory of AirPlay and Bluetooth devices and Golpo remembers nothing for them. It SHALL NOT start remote playback automatically at launch.

#### Scenario: Last Cast speaker
- **GIVEN** the user last cast to "Kitchen"
- **WHEN** the picker opens and "Kitchen" is available
- **THEN** it is listed first among Cast devices

#### Scenario: No automatic cast
- **GIVEN** the last session was on "Kitchen"
- **WHEN** the app is launched
- **THEN** playback starts on the phone route

### Requirement: Permissions on first use
The system SHALL NOT ask for nearby devices permission (Android) until the user first opens the picker or chooses Cast, SHALL explain the reason first, and SHALL keep working without Cast if the permission is denied. On iOS the system SHALL never ask for local network access.

#### Scenario: No prompt at launch
- **GIVEN** a fresh install
- **WHEN** the app is used for local playback only
- **THEN** no local network or nearby devices prompt appears

#### Scenario: Explanation first
- **GIVEN** the permission was never requested
- **WHEN** the user first opens the picker
- **THEN** an explanation is shown before the system prompt

#### Scenario: Permission denied
- **GIVEN** the user denied the permission
- **WHEN** the picker opens
- **THEN** phone, wired and Bluetooth outputs work and a row explains how to allow Cast devices in settings

#### Scenario: Explanation before the Nearby devices prompt
- **GIVEN** Android with Nearby devices not allowed and the picker never opened before
- **WHEN** the user opens the picker
- **THEN** a one-line reason with Allow and Not now is shown and no system prompt has appeared yet

#### Scenario: Allowed Nearby devices moves playback directly
- **GIVEN** the Nearby devices explanation is shown and Bluetooth headphones are playing
- **WHEN** the user taps Allow, accepts the system prompt and taps "This phone"
- **THEN** the Bluetooth device is listed by name and the sound moves to the phone speaker without opening the system switcher

#### Scenario: Declined Nearby devices keeps the system switcher
- **GIVEN** the Nearby devices explanation is shown
- **WHEN** the user taps Not now and opens the picker again later
- **THEN** the picker still lists the outputs, a row tap opens the system output switcher and the explanation is not shown again

#### Scenario: Nearby devices declined for good
- **GIVEN** the user refused the Nearby devices prompt so that it no longer appears
- **WHEN** the user opens the picker
- **THEN** a line explains it can be allowed in the system settings and its button opens them

### Requirement: Output errors
The system SHALL report output failures in plain words with a way forward: device unavailable, connection failed and receiver busy, without losing the position. A choice that does not start (also a format the receiver cannot play and a phone that is not on the network) SHALL leave the phone exactly as it was: playing stays playing, paused stays paused, at the same position, and nothing sounds from the receiver. A session that is lost or ends SHALL leave the book paused on the phone and SHALL NOT start sound from the phone speaker by itself. In every case "This phone" stays in the picker as the way back. Retry tries the same speaker again, Take over takes a speaker that plays for another app, Cancel dismisses the message. These errors are for Cast; AirPlay and Bluetooth failures are the system's, and the picker keeps the output as it was.

#### Scenario: Device unavailable
- **GIVEN** the user picks a speaker that has just gone offline
- **WHEN** the connection is attempted
- **THEN** "Kitchen is not available" is shown and playback stays on the current output

#### Scenario: Connection failed
- **GIVEN** a Cast session cannot be established
- **WHEN** the attempt times out after 15 seconds
- **THEN** an error with Retry is shown and playback continues where it was

#### Scenario: Receiver busy
- **GIVEN** "Kitchen" is playing for another app
- **WHEN** the user picks it
- **THEN** a message says it is in use and the user can take over or cancel

#### Scenario: Retry
- **GIVEN** a Cast session could not be established
- **WHEN** the user chooses Retry and the speaker answers
- **THEN** the book moves to "Kitchen" at the position it had reached

#### Scenario: Take over
- **GIVEN** "Kitchen" is playing for another app and the user was told so
- **WHEN** the user chooses Take over
- **THEN** the book plays on "Kitchen" from the same position

#### Scenario: Paused stays paused
- **GIVEN** a book is paused at 20:00 and "Kitchen" cannot be connected
- **WHEN** the user picks it
- **THEN** the phone stays paused at 20:00 and nothing sounds anywhere

### Requirement: Picker accessibility
The picker SHALL label each row with name, kind and state, SHALL give every control a touch target of at least 44 by 44 points, SHALL work at 200 percent text size, and SHALL announce output changes to a screen reader.

#### Scenario: Row label
- **GIVEN** a screen reader is on
- **WHEN** focus moves to the current row
- **THEN** it reads "AirPods Pro, Bluetooth, selected"

#### Scenario: Announcement
- **GIVEN** a screen reader is on and audio plays on the speaker
- **WHEN** audio moves to wired headphones
- **THEN** it announces "Playing on headphones"

#### Scenario: Targets and text size
- **GIVEN** text size is 200 percent
- **WHEN** the picker is opened
- **THEN** names wrap without clipping and each row is at least 44 points tall

### Requirement: Landscape picker layout
In landscape the Output control SHALL stay in the player's controls column, and the picker SHALL open as a side panel or sheet that fits the height, with the list scrolling and the volume control always visible.

#### Scenario: Landscape picker
- **GIVEN** the player is in landscape
- **WHEN** the user taps the Output control
- **THEN** the picker opens without covering the transport controls beyond its panel and playback continues

#### Scenario: Many outputs
- **GIVEN** eight outputs are available in landscape
- **WHEN** the picker is open
- **THEN** the list scrolls and the volume control stays visible
