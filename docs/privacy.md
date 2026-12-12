# Privacy and data handling

This page describes exactly what Lupa keeps about the traffic of an application, for the person who has to decide
whether it may be switched on. It describes the software as it is, including what it does not do.

Lupa is self-hosted. The server runs where you run it and keeps its files in its own data folder. Nothing is sent to
the people who make Lupa.

## What is stored about a request

Only for applications whose request storing is on (it can be stopped per application in the Requests screen).

| Kept | How it is protected |
|---|---|
| Method, address, status, duration, time, which instance served it | The query string is kept, but the value of any parameter named like a credential (password, token, key, secret, auth, session, and similar) or on the Settings list is replaced by `***`. |
| Request headers | `Authorization`, `Cookie`, `Set-Cookie`, and headers with a sensitive name are never stored. The rest (host, user-agent, content-type, and so on) are stored. |
| The exception, if there was one: class, message, stack | Stored as written: free text has no field names to go by. |
| The variables of the methods an exception passed through ("values at the error") | A variable whose name is on the Settings list is replaced by `***`. |
| Log lines written while the request was served | Stored as written: a log line has no field names to go by. |
| The SQL of database calls, with its placeholders | Values bound to the placeholders are never read or stored. A statement written with literals inside the text is stored with those literals. |
| Request and response **bodies** | **Off unless the application sets `lupa.capture.bodies=true`.** See below. |

## Masking

**Lupa ships with nothing hidden. Fill in the list before you connect an application that handles real data.**

- The list of names lives on the server's Settings page and applies to every connected application. A value whose
  variable, field, query parameter or body field has a listed name is replaced by `***` inside the application, before it is sent.
- Only someone who sees and may change every application can edit the list, and each change is written to the history.
  Agents fetch the current list every few seconds. Values captured before a name was added stay as they were stored.
- Only names count: card numbers, tokens, passwords or e-mail addresses under a name that is not listed, or inside free text, are shown.
- `--mask a,b` / `lupa.mask` adds names for one application, on top of the list.
- Until an agent has reached the server for the first time (starting up, or no server), it hides sensitive-looking names
  and shapes (card numbers, tokens, e-mail addresses, phone numbers), so nothing is shown by accident in that short window.
- Request headers that carry credentials are never stored and query parameters named like one are always replaced, whatever the list says (see the table above).

**What masking cannot do.** It does not recognise a person's name, a postal address, a national identity number, a health
detail, or free text in which someone describes themselves, unless the field has a listed name. Whoever enables
body capture should assume such data can appear in what is stored, and decide with that in mind.

## Bodies

Off by default. When switched on for an application:

- Only text bodies (JSON, XML, forms, plain text) are kept, up to 16 KB each; files and images are not.
- The masking above is applied inside the application's process, before anything leaves the machine.
- They are subject to the same retention, access control and audit as the rest of the request.

A reasonable first step is to switch bodies on only in a test or staging environment, look at what is stored, and decide on production afterwards.

## How long, who can see it, what is logged

- Retention is 5 days by default and at most 14, set by an administrator. Expired requests are deleted every few minutes, from memory and from the file.
- A request someone **picks** is kept until it is unpicked (at most 200 per application). Picking is recorded in the audit log.
- An application also has a size limit (default 2048 MB); the oldest unpicked requests go first.
- A person sees requests only of the applications their account may see. Only an administrator changes retention.
- Opening the list, a request, the combined queries, and every replay is written to the audit log with the person's name.

## Sending a request again

Only to addresses an administrator listed and confirmed as test environments. A request that changed data last time is not
sent until the person confirms it. Values that were masked are sent as `***`, never restored.

## What is not built yet (for the review)

- Deleting everything about one person on request: there is no delete-by-person. Data leaves when it expires; an administrator can stop storing for an application, and stored requests can be removed by deleting the data files.
- An allowlist mode for bodies (keep only fields named in advance, mask everything else). Recommended before bodies are switched on for production.
- Encryption of the data files at rest: the files are plain text in the data folder, so the folder needs the disk encryption and access rights you use for other application data.

## Questions for the person reviewing

1. On what basis do you process this data (for example legitimate interest in operating and fixing the service), and does it need to be in your records of processing?
2. Is a data protection impact assessment needed for your use?
3. Is 5 days (up to 14) acceptable, and may requests be picked and kept longer?
4. Who in the company may have an account that sees an application's requests?
5. May bodies be switched on in production, in staging only, or not at all?
