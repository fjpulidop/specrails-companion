# Security Policy

## Supported versions

Only the latest release gets security fixes. The web app at [specrails.dev/companion-app](https://specrails.dev/companion-app/) is always the latest, and so is the one at [companion.specrails.dev](https://companion.specrails.dev/).

## Report a vulnerability

**Please do not open a public issue.** Use GitHub's [private report form](https://github.com/fjpulidop/specrails-companion/security/advisories/new) and include what the problem is and its impact, how to reproduce it, and your app, Desktop and browser versions.

| Step | When |
|------|------|
| We confirm we got it | 48 hours |
| We assess how serious it is | 7 days |
| We tell you the plan to fix it | 14 days |

Please give us reasonable time to fix it before you publish it, and do not touch other people's data or services while testing. We credit you in the advisory unless you prefer not to be named.

## Scope

- **Here:** the Companion app, including the web apps at specrails.dev/companion-app and companion.specrails.dev.
- **[specrails-desktop](https://github.com/fjpulidop/specrails-desktop/security):** the gateway the app talks to, its permissions and device approval, and the encryption of the cloud (`companion-cloud.js` is built there).
- **[specrails-web](https://github.com/fjpulidop/specrails-web):** the site and the connection mailbox.

## How it is protected, and its limits

### Connected directly to a computer

- Pairing needs a QR code in each direction and a one-time secret, or a code that works once, for three minutes, and a 4-digit number that you confirm on Desktop is the one your phone shows. Desktop gives the device a token, which it checks on every request and you can revoke.
- Traffic goes through an encrypted WebRTC data channel, directly between the two devices.
- The mailbox at specrails.dev relays connection details when you pair with a code and when the app reconnects, and deletes them after 60 seconds. When it reconnects, the phone asks Desktop to prove that it is the one it was paired with, and only then sends its token. A Desktop too old to prove it is still accepted, unless it has proved it once.
- On the web, the token is in the browser's storage for the site, and offline reads are kept unencrypted there. So is what you write to your agents, until it is sent, so that a page that closes does not lose it. Anyone with your unlocked device can open them.
- The web app at specrails.dev/companion-app runs code from third-party servers: Flutter's engine from Google (gstatic.com) and, to scan a QR code, a reader from unpkg.com. Neither is sent project data.
- A paired device can do what Desktop's **Settings ▸ MCP** allows. Pair only devices you trust.
- **If you lose it,** revoke it on every computer it was paired with, in **Settings ▸ Mobile**: each computer has its own list, and it stops being let in at once. What it kept to read offline stays on it.

### Through the cloud

Optional: nothing goes to the cloud unless you put a project in one of its profiles and sign in.

**What the server can and cannot see.** Desktop encrypts everything before it leaves the computer. The server has no key, and it sees:

- your GitHub account's number and name (the sign-in asks for no access to your repositories);
- the names and kinds of your computers and phones, and when each was last seen;
- which computer is at work, on something it cannot name;
- how many records there are, their size, when they change and who changed them;
- when a phone asks a computer for something: which phone and which computer, when, its size, whether it is urgent and whether it was taken or answered;
- which phones have notices on, from which computers, when a phone renews them and for which days.

It does not see the names of your projects, your Specs, your missions or anything written in them, nor what is asked or answered. It does not see your notices either: they do not go through it, and nobody tells it when one is sent. It can guess when some of them go out, such as the first one of a day, because the computer that sent it then changes one of its encrypted records. It could hide a change or an order, or delay it; it cannot make one up.

Deleting the account, on one of your computers in **Settings ▸ Profiles**, deletes all of that and the encrypted records, for good, except a random number with its date, to delete it again if the server ever goes back to a copy, and the GitHub number of an account that was invited or blocked by hand. The daily copies of the server go on having it, with the records as encrypted as they were, for up to about five weeks. The [privacy policy](https://specrails.dev/privacy) has the rest.

**Letting a phone in.** A phone that signs in reads nothing until you let it in on a computer, after comparing the letters both show. Different letters mean that somebody is in the middle, or that one of the two needs updating: do not let it in. Signing in to your GitHub account is not enough to read anything.

**On the phone.** Its private key is made in the browser, which does not hand it out. The copy is stored as it came, encrypted, and what is opened stays in memory. What you write to your agents is kept in the browser's storage for the site, unencrypted, until it is sent. Signing out, being removed and the account being deleted erase all of it; the last two, the next time the phone reaches the cloud. Of those two it keeps only why it is out, to say so each time it opens until you sign in again or go back from there. Signing out erases before it tells the cloud. If the cloud could not be told, the phone says so, unless the app was closed before it knew: it can read nothing more, but it takes up a place in your account until you remove it on a computer, in **Settings ▸ Profiles**.

**Asking a computer for something.** What the phone asks is sealed for one computer and carries proof of which phone asked. That computer does it only if you turned on **Accept orders from** this phone there, in **Settings ▸ Profiles**; each computer decides for itself. It checks again that the thing is still as you saw it, does it once, and leaves it undone when it was off for more than an hour.

- *It can* launch a saved Spec or a chain, stop, discard or deliver a Spec, answer a change its agent proposes, hold a chain, and write to the agent of a mission, answer it or interrupt it. An agent that receives a message works with the permissions it has on that computer.
- *It cannot* write or edit a Spec, change its rules or limits, start a mission, merge, accept a command nobody had accepted on that computer, let anybody in, change keys or settings, or delete records.
- Nothing is asked by opening the app, a link, an address or a notice: only by a tap on that very thing. An address that somebody else wrote can only open a screen of your own projects, or the list of what waits for you. What a computer answers is shown as plain text.
- The browser keeps which things were asked and how they ended. What a message said is kept until its computer has it or you throw it away; titles and what the computer said are never kept unencrypted.

**The direct line.** With the app on the screen, a phone asks a computer that accepts its orders for a direct line, and both talk over an encrypted WebRTC data channel. With the app in the background it lasts less than a minute.

- It is asked for and answered inside sealed messages, as any order, with the fingerprints of both ends and a word that works once. The server sees one more order, as any other: it cannot read it, join the line or put itself in the middle.
- Nothing more can be asked over it: each order is the same sealed one, with the same checks, and it is done once whichever way it arrives. Besides, the computer sends over it the mission that is on the screen, as it is at that moment.
- When you stop accepting orders from the phone or remove it, the line is cut at once.
- The computer opens ports for it only meanwhile. It closes them if nobody gets to connect in 25 seconds, after 45 seconds of silence, when the phone leaves, and on anything that the app would not say. It says its address in the local network only to a phone that goes out to the internet through the same place.
- Both ask `stun.cloudflare.com`, a public server of Cloudflare, for the internet address they have. That server sees the address and when it was asked, and nothing else. Each of the two gets to know the internet address of the other. No server carries what they say.

**Notices.** They are off until you turn them on, in the app's **Settings ▸ Cloud ▸ Notices**. Then the computers whose letters you compared on this phone, and where this phone's letters were compared too, send it a notice when an agent waits for you, when one answers what you wrote from here, and when a Spec stops or one built alone is ready. Turn them off for one computer on the phone, or for one phone on the computer, in **Settings ▸ Profiles**.

- *Nobody on the way can read one.* Each computer encrypts it for that phone. The company that delivers it (Apple, Google or Mozilla, whichever your browser uses) sees that it comes from Specrails, the internet address of the computer, when it sends, to which phone, and which ones are about the same thing. It does not see what they say.
- *Whoever holds the phone can*, with the screen locked too. That is why they name nothing unless you choose **With names**, which adds the project and the Spec or the mission.
- *What a computer has to send them* does not let it read or ask for anything, and the server gives it to that computer sealed.
- *How they went* is told by each computer: for each phone, whether the last one was taken, and when the first one of that day that went the same way was sent. All the computers and phones of the account can read it.
- *What this phone keeps of them* is which computers could send it one and which of the things they are about you have seen: their identifiers, with no title or name. It goes when you sign out.
- *They do not stop at once everywhere.* Turning them off, or signing out, ends them on the phone at that moment. If the browser could not do it, it is tried again the next time the app opens. What the company already has may still come out, for up to 12 hours. A computer you remove, if somebody made it go on, could send for up to a day; with the help of whoever runs the server, for up to about six weeks. Opening the app on the phone ends it, unless whoever runs the server also hides from the phone that you removed that computer: then each opening gives it more time. Turning that computer off in the phone's notices ends it whatever the server does. What a computer sent in time may come out later, if the phone was off: whoever sends one says how long the company keeps it, and Desktop says 12 hours.

**A stolen phone** that is unlocked can open the app and read every project of every profile. It can also ask for everything in that first list, of each computer that accepts its orders: spend your agents' quota, stop or discard work, open pull requests and tell your agents what to do in the projects they have. So turn that on only where you use it.

Remove the phone on any computer, in **Settings ▸ Profiles**: it receives nothing more, what is written after that uses a new key, and your computers stop doing what it asks as soon as they know. To stop one computer at once, turn off **Accept orders from** that phone there. What the phone had already read stays with whoever has it, and notices that were already on their way may still come out, for up to 12 hours.

This does not end a direct connection. If you also paired that phone with a computer, revoke it there too, in **Settings ▸ Mobile**, on each computer you paired it with. Desktop reminds you when you remove a phone, and can end the pairing of that computer in the same step.

**You trust whoever serves the page.** companion.specrails.dev is a web app: whoever controls it, or manages to change what it sends, could use the keys of the phones that open it: read what they read, and ask what they can ask. This is the weakest point of the cloud on a phone, and why that address is kept apart:

- everything it runs comes from its own address, and its Content Security Policy lets it talk only to the cloud and to the mailbox of the direct connection;
- what shows the notices with the app closed ([`notices-worker.js`](web/cloud/notices-worker.js)) has no key, asks the network for nothing and never serves the page;
- the script that has the keys is in this repository with its hash and the Desktop commit it comes from;
- it has an FTP account of its own. Publishing checks the server's certificate, that the release was built and signed by this repository's workflow, and that what is live is what was uploaded.

If that page were ever changed by somebody else, treat every phone that opened it as stolen.
