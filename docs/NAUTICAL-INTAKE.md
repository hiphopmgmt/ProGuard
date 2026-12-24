# Vessel registration from documents

The new-vessel form in /erp/embarcacoes classifies each page before applying fields. The title provides the vessel and owner. The operator credential is displayed for review and attached through the existing document upload. It grants no privileges and creates no pilot account. The insurance document supplies the insurer, policy number and policy expiry. A mixed credential and title on one page requires separate pages. Missing dates remain empty.

The form reads text PDFs directly and runs local OCR on scans and images. The web build packages the English and Portuguese models. Review OCR spellings and identifiers, particularly with low-resolution photos. Reader limits are 10 MB per file and five PDF pages. The existing 620 KB PDF attachment limit is independent of reading. New owners require a valid CPF or CNPJ, address and explicit CRM confirmation. Existing owners require selection. A name match alone cannot link a record. Jet plan and payment choices remain operator decisions.

Registration is an operational action. Confirming a new vessel opens a descent request and can queue notifications. Rehearse with synthetic data and isolated services. Never save fictitious owners in a live department.

## Acceptance and rollback

- Run node --test tests/nautical-document.test.mjs tests/nautical-intake.test.mjs for extraction, identity separation, order independence, invalid dates, conflicting titles and split labels.
- In an isolated department, test one text PDF and separate photos of the same pages. Use different driver and owner names. Compare the title registration, CRM owner, policy and date after saving. Repeating the same request key must return the original vessel.
- Removing a document re-evaluates the remaining set. Check manual edits and verify that a conflicting title blocks submission until removed.
- Revert this change and rebuild to restore the prior reader. No schema changes are required. Existing registrations remain in place.
