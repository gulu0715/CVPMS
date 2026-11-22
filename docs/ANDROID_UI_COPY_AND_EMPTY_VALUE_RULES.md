# Android UI Copy and Empty-Value Rules

These rules apply to every Android screen and role (Admin, Guard and Resident).

## 1. Keep operational screens concise

- Do not add explanatory paragraphs that repeat what field labels, placeholders, section titles or buttons already communicate.
- Prefer a short field label and a useful placeholder over a paragraph describing how to fill in the form.
- Remove generic instructions such as "complete the details below", "choose the exact Unit", or "tap to continue" when the interface already makes the action clear.
- Keep only information that changes a user's decision or prevents a meaningful mistake.
- Keep essential security warnings and destructive-action confirmations. Shorten them where possible, but do not remove the consequence of the action.
- Error messages, validation feedback, empty-state messages and confirmation summaries are functional UI content, not redundant help text.

## 2. Display missing values as a dash

- Every data value shown to a user must display `-` when the backend value is null, empty or whitespace-only.
- Use the shared helper `displayOrDash(value)` for displayed String values.
- Use `detailField(...)` and `DetailValueRow(...)` for record-detail rows so missing fields stay visible as `-`.
- Apply the same rule to cards, lists, profile data, household/member data, parcel identity, tracking references, timestamps, status badges and selected-option labels.
- Never display Kotlin `null`, the literal string `null`, or an empty text row for an optional value.

## 3. Keep display placeholders out of stored data

- The dash is a presentation fallback only.
- Do not put `-` into form state, request payloads, database inserts/updates, search matching, OTP inputs or identifiers.
- Optional fields that the user leaves blank must remain blank/omitted (or JSON null where the API contract requires it).
- Do not replace genuine business states such as Unassigned, Pending, Not generated or No results with a dash. Those are meaningful statuses, not missing values.

## 4. Review checklist for every new or changed screen

- [ ] Does any paragraph repeat what the control already says?
- [ ] Are field labels and placeholders sufficient to complete the task?
- [ ] Are essential safety/security and destructive-action consequences still clear?
- [ ] Do null, empty and whitespace-only values display as `-`?
- [ ] Are all optional fields rendered consistently, including details and secondary metadata?
- [ ] Is `-` used only for display and never submitted or persisted?
- [ ] Are English and Chinese UI strings both concise and consistent?

A unit test for `displayOrDash` is maintained in `DisplayOrDashTest.kt`.