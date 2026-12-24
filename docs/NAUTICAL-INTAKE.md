# Vessel registration from documents

The new-vessel form in /erp/embarcacoes classifies each page before applying fields. The title supplies vessel identity and takes precedence for the owner. A single compatible license can propose the name, validated CPF and address in the new-owner dialog. Conflicting credentials remain separate for review. License number, category and expiry are read-only in the dialog and are not stored as CRM attributes. The operator credential is displayed for review and attached through the existing document upload. It grants no privileges and creates no pilot account. The insurance document supplies the insurer, policy number, coverage start and coverage end. The reader accepts labels such as início de vigência às 24 horas de and término de vigência às 24 horas de, with the date on the same line or the next line. A mixed credential and title on one page requires separate pages. Missing dates remain empty.

The form reads text PDFs directly and runs local OCR on scans and images. The web build packages the English and Portuguese models. Review OCR spellings and identifiers, particularly with low-resolution photos. The registration form reads every PDF page and attaches the original file to the vessel. New owners require a valid CPF or CNPJ, address and explicit CRM confirmation. Existing owners require selection. A name match alone cannot link a record. Jet plan and payment choices remain operator decisions.

Registration is an operational action. Confirming a new vessel opens a descent request and can queue notifications. Rehearse with synthetic data and isolated services. Never save fictitious owners in a live department.

## Intake controls and image checks

The manufacturer and model comboboxes sort using Brazilian Portuguese collation with numeric ordering. Free text remains available. The owner search links by customer ID only. The jet plan uses a two-option radio group with no preselected charge.

For a bilingual two-column title, OCR uses sparse text boxes and independent vessel and engine columns. When a registration label is identified without a value, the reader retries the narrow strip immediately below the label. Compare the result with the original before saving. Test split alphanumeric codes, zero passenger counts, dates and masked engine fields.

## Acceptance and rollback

- Run node --test tests/nautical-document.test.mjs tests/nautical-intake.test.mjs for extraction, identity separation, order independence, invalid dates, conflicting titles and split labels.
- In an isolated department, test one text PDF and separate photos of the same pages. Use different driver and owner names. Compare the title registration, CRM owner, policy and date after saving. Repeating the same request key must return the original vessel.
- Removing a document re-evaluates the remaining set. Check manual edits and verify that a conflicting title blocks submission until removed.
- Revert this change and rebuild to restore the prior reader. No schema changes are required. Existing registrations remain in place.

## Photographed small-craft titles

Image OCR estimates rotation from groups of horizontal rules, normalizes uneven illumination locally and uses sparse text boxes for cards inside portrait photographs. For older TIEM cards, nautical-document.mjs reads centered cells under their Portuguese captions and hull particulars alongside their labels. Owner details stay in the owner block. The constructor is separate from the engine brand. A single power value in HP is shown for motor 1. Review every proposed identifier and date before registration. Heavy perspective, blur, reflections and stamps can still obscure characters.

Run node --test tests/nautical*.test.mjs. Check an angled, shaded JPEG with interleaved address and vessel lines, a bilingual title, a license and a text PDF. Use fictitious personal details. Revert the web change to restore the prior reader. No schema changes are required.
