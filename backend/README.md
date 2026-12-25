# Backend

Last updated: 2026-12-26

**This backend is switched off.** It ran on Silicon Cells, which was turned off on purpose in December 2026, and its address no longer resolves. It will move to Silicon Cloud when that exists. [`TODO.md`](../TODO.md) has the steps. Until then, nothing below can run.

It has no server code of its own. It is a database schema, a few database functions and one scheduled job. A Silicon Cell added sign-in, a REST API and live updates on top. The Mac app sends data to it. The website and phone apps read it and send answers back.

## How it works

1. A person signs in through the Cell's hosted page, which uses Silicon Accounts. The app gets a session.
2. Each Mac, phone or browser registers with `register_device`.
3. The Mac sends its status, agents, recent log lines, questions and usage in one `push_batch` call. Sending the same batch twice is safe.
4. The website and phones read the tables and listen for changes.
5. Someone answers a question with `answer_question`. The first answer wins. The Mac receives it live, or in the reply to its next `push_batch`.
6. Every 15 minutes a job expires old questions, deletes old rows and marks silent Macs offline.

| Path | What it is |
| --- | --- |
| `migrations/0001_init.sql` | All tables, access rules and functions. |
| `jobs/prune.json` | The 15-minute cleanup job. |
| `smoke_test.py` | An end-to-end check against the live backend. |

There is no OpenAPI file. [`docs/BACKEND.md`](../docs/BACKEND.md) is the agreement every app follows. The main calls are:

| Call | What it does |
| --- | --- |
| `GET /auth/sign-in` | Hosted sign-in. Returns the session to an allowed address. |
| `POST /rest/v1/rpc/register_device` | Adds a Mac, phone or browser. |
| `POST /rest/v1/rpc/push_batch` | The Mac's one call for sending data and getting answers. |
| `POST /rest/v1/rpc/answer_question` | Answers a question from the website or a phone. |
| `POST /rest/v1/rpc/usage_heatmap` | Hourly usage for the pattern screens. |
| `/realtime/v1/websocket` | Live changes. |

## Run and test

These worked while the Cell was on.

```sh
silicon-cells migrations silicon-mode push ./backend/migrations
python3 backend/smoke_test.py
```

The smoke test signs in as the local Silicon, adds a throwaway Mac, sends a question, answers it, checks the Mac receives the answer, and deletes the Mac.

## Settings and addresses

- Address: `https://silicon-mode.cells.teamofsilicons.com`. Accounts app: `silicon-mode`.
- The publishable key is meant to be public. It is in `web/lib/config.ts`.
- The secret key and database password are in `~/.silicon-mode-secrets/` on the build Mac, never in the repo.
- Each app has its own copy of the address and key. [`TODO.md`](../TODO.md) lists the files.
- Allowed sign-in return addresses: `https://mode.teamofsilicons.com/auth/{callback,mac,android,ios,app}`, `http://127.0.0.1:47291/auth/callback` for the Mac, and local development addresses.

## Where data is kept

In the Cell's Postgres database. Log lines are kept for 3 days. Finished questions, answers and ended sessions are kept for 30 days. Hourly usage stays.

## Things that surprise people

- Every table has a rule that a person sees only their own rows. The publishable key gives no access without a sign-in.
- Do not edit a migration that has been applied. Add a new numbered file.
- An answer must match a question that is still open and not expired, or the database refuses it.
