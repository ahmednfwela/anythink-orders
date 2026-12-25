# Orders: a Flutter app on Anythink

A small app that signs a user in to a free [Anythink](https://anythink.cloud) project and shows their own orders over the REST API. You can also create an account, add an order and sign out.

<img src="docs/orders.png" alt="List of three orders" width="270">

I set the project up in the dashboard. The app calls the REST API with `http` and keeps the session in `flutter_secure_storage`. The code a package would replace is in [`lib/src/anythink`](lib/src/anythink), about 500 lines.

## Try it

You need Flutter 3.50 or newer.

```bash
flutter run
```

The app uses my free project. Create an account, open the link in the confirmation email, then sign in. Your list starts empty because you only see your own orders.

## What a package should hide

**Refreshing the session.** This is most of the work. If an app gets it wrong, people are signed out for no reason they can see.

- Calls that find the session expired at the same moment share one refresh, because the docs say a refresh token works once.
- The new refresh token is saved before the app uses it. If the app is killed first, the old token may no longer work.
- A slow refresh is allowed to finish after the screen has stopped waiting. Its answer holds the new token.
- With no connection, the session stays. It ends only when the refresh returns 400 or 401.
- A 401 also starts one refresh and one retry, because the phone's clock can be wrong.
- Signing out wins over a refresh that is still running, and the token from that refresh is revoked too.

**Storing the session.** It belongs in the Keychain or behind the Android Keystore. It should be readable after the first unlock, so a push can wake the app, and it shouldn't be copied to a new phone. The app must still start when it can't be read. iOS also keeps Keychain entries after an uninstall, which this app doesn't handle yet.

**Errors.** An error can be plain text, JSON in a few shapes, or empty. A proxy in between can answer 200 with a web page. The app gets one sealed type with a message it can show and the original error for logs.

**Writes without an answer.** If the connection drops during a `POST`, the record may already exist. The app says so instead of asking the user to try again. I found no idempotency key for records in the docs. With one, a package could retry safely.

**Types.** The API stores `"two"` in an integer field as null and returns 201. It also accepts a record without its required fields, which [the docs](https://docs.anythink.cloud/reference/field-types) explain. Dart classes generated from the project's OpenAPI document would catch both before sending.

State management, routing and the sign-in screen should stay in the app. The package only needs to give it a session to listen to.

## What the package needs next

I haven't built these. The details come from the docs.

- **Apple and Google sign-in:** swap the identity token for a session. Apple only sends the user's name the first time, so the package has to pass it on.
- **Push:** register again when the token changes, and report taps on action buttons. At sign-out, delete the FCM token on the phone. Otherwise the next person to sign in there gets a 409, and only an administrator can remove the old device.
- **Magic links:** open the link in the app and finish signing in. I found the email template in the docs, but no endpoint.
- **Files:** upload with progress, up to 50 MB, and follow the one-minute redirect for private downloads.
- **Subscriptions:** send the StoreKit transaction to Anythink, then answer one question: does this user have access? That has to check `matched_known_plan` as well as `has_access`.
- **Rate limits:** wait `retry_after` seconds after a 429.

This is how I'd like it to look. Most names come from the docs and the TypeScript SDK.

```dart
final anythink = Anythink(
  apiUrl: Uri.parse('https://api.uk01-lon.anythink.cloud'),
  projectId: '85425686',
);

await anythink.auth.signIn(email: email, password: password);
await anythink.auth.signInWithApple();
anythink.auth.sessions.listen(onSessionChanged);

final orders = anythink.entity('orders', Order.fromJson);
final page = await orders.list(sortBy: 'created_at', descending: true);
await orders.create(order.toJson());

await anythink.files.upload(receipt, onProgress: showProgress);
await anythink.push.register(fcmToken);
final entitlement = await anythink.subscriptions.entitlement();
```

## What worked well

Creating the entity in the dashboard gave me its endpoints straight away. Row-level security worked the first time: whoever creates an order can read it with no extra setup, and anyone else gets the same 404 as for an order that doesn't exist.

## Tests

`flutter test` runs 40 tests against a fake server that follows the token rules in the docs. Three more use the live project when you give them two confirmed accounts:

```bash
LIVE_ALICE=email:password LIVE_BOB=email:password flutter test test/live_test.dart
```

They check that Bob can't see Alice's order, that five calls at once on an expired session all succeed, and that a wrong password gives a readable message.

On every push, [CI](.github/workflows/ci.yml) runs all of them. It also signs in to the live project on an Android 15 emulator and an iPhone simulator, then rebuilds the app from the saved session and checks that the user is still signed in.

## Use your own project

```bash
flutter run \
  --dart-define=ANYTHINK_API_URL=https://api.uk01-lon.anythink.cloud \
  --dart-define=ANYTHINK_PROJECT_ID=12345678
```

The address is under Technical details in the dashboard. The project needs:

- an `orders` entity with `reference`, `item`, `quantity`, `total` and `status`, and row-level security on
- a role for app users with **API Access**, and only **Read** and **Create** on `orders`
- **Anyone can sign up** switched on, with that role as the default
