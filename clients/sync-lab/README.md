# Local sync experiment

This isolated test exercises a Swift CryptoKit producer, an in-memory transport and a JavaScript reader packaged for a mini program. It has no listening port, persistent database or production API. No client ships the experiment.

A fixture generates independent read, write and encryption keys. AES-GCM binds each snapshot to a channel, revision and expiry. The relay receives the encrypted snapshot plus those metadata and an access token. The decryption key stays with the clients. Pairing in this test uses a local process pipe. The test checks altered packets, stale revisions, expiry, revocation, wrong credentials and duplicate imports.

The payload can include titles, authors, identifiers, decisions, dates, scores and local role selections. The producer omits free-form notes, links and portal credentials. Treat decrypted backups and pairing material as private. A public deployment still needs an approved provider, processing region, retention and deletion policy, consent UI, authenticated pairing, durable revision counters, device revocation, key handling and an independent security review.

Run from the repository root with Node 22+, pnpm and Swift for macOS. Use a temporary directory so the test writes no generated code to the app.

```sh
lab="$(mktemp -d)"
cp clients/sync-lab/package.json "$lab/"
(cd "$lab" && pnpm install --ignore-scripts)
bash clients/sync-lab/test.sh "$lab"
```
