# Data

| File | Description |
|---|---|
| `raw/cleaned_dataset.csv` | Collected SMS inbox export, unmodified: 8,806 messages received on one phone in the Philippines between September 2022 and August 2026. |
| `messages.jsonl` | Prepared by `tool/convert_messages_csv.dart`: one JSON object per line, `{"text": ..., "label": "ham" \| "spam", "category": ...}`. 1,468 messages: 912 ham, 556 spam. |

Regenerate the JSONL file with:

```shell
dart run tool/convert_messages_csv.dart data/raw/cleaned_dataset.csv data/messages.jsonl
```

## Raw CSV format

Columns: `date_received`, `date_read`, `sender`, `category`, `text`,
`has_redaction`. Text fields may span several lines and are quoted.

| Category | Meaning |
|---|---|
| `spam` | Unsolicited gambling promotions, phishing, fake bank/e-wallet warnings, job and loan scams |
| `ads` | Legitimate promotions from banks, telcos and shops |
| `gov` | Government advisories |
| `notifs` | Transaction and service notifications |
| `otp` | One-time passwords |

## Preparation

1. Rows with `has_redaction = True`, and rows whose text is empty,
   `<REDACTED>` or `<BLANK>`, are dropped (6,847 rows).
2. `spam` is kept as `spam`; `ads`, `gov` and `notifs` become `ham`.
3. Near-duplicates are removed **before** splitting (491 rows). Messages are
   compared on a normalised template: lower case, links removed, digit runs
   replaced by `0`, punctuation removed. This stops the same scam template,
   sent many times with different links or amounts, from appearing in both
   the training and the test set.

## Privacy

Messages with personal data (OTPs, balances, transfers, messages from
contacts) were replaced by `<REDACTED>` before the data was shared, and
private sender names were replaced by `redacted_business`,
`redacted_contact` or `redacted_individual`. Spam sender numbers are partly
masked (`+6396956***93`).

Some promotional texts still address the phone owner by first name. Check
the data before publishing this repository, and remove or replace those
names if needed.

Some spam messages link to gambling, phishing or adult sites. Do not open
the links.
