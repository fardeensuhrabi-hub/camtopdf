# CamtoPDF for iPhone — GitHub Actions route

CamtoPDF is a tiny native iPhone scanner with a dark design and lime-green
accent. One single flow, no settings, no accounts, everything on the device:

1. **Welcome** — tap **Allow Camera** (shown only until permission is granted).
2. **Camera** — fullscreen camera that finds the document edges live (lime
   outline + "Document detected") and captures automatically when the page is
   steady. There is also a manual shutter, a flash (torch) toggle, a page
   counter, and a **Done** button.
3. **Pages** — each page is cropped and flattened to the document, shown in a
   grid where you can drag to reorder or tap the trash to delete.
4. **PDF ready** — one tap creates a single compressed PDF (small file).
   Share it with the standard share sheet, or send it straight to **WhatsApp**
   or **Mail**. The temporary PDF is deleted after sharing; the app keeps no
   stored files.

You do not need a Mac. GitHub's cloud Mac builds the app for you. There are
two routes:

- **Free route (AltStore):** GitHub builds an unsigned IPA file. You install
  it on your own iPhone from Windows with AltStore and your free Apple ID.
  Apple expires free-signed apps after **7 days**, so AltStore must refresh
  the app on your home Wi-Fi. You can have at most **3** such apps at once.
- **Paid route (TestFlight):** With the Apple Developer Program ($99/year),
  GitHub builds, signs, and uploads the app to TestFlight. No 7-day expiry,
  and you can later publish to the App Store.

> **Safety rule:** Never share your Apple ID password or your `.p8` API key
> file in chat, and never put them in the GitHub repository. Secrets go only
> in GitHub's encrypted Secrets settings (paid route, step 5).

---

## Step 1 — Create a GitHub account and repository

1. Go to <https://github.com> and create a free account (skip if you have one).
2. Click **New repository**.
3. Name it `CamtoPDF-iOS`.
4. Choose **Public** or **Private**:
   - **Public:** GitHub's standard macOS build minutes are free. Anyone can
     see the code. There are no secrets in this code, so public is fine.
   - **Private:** The code is hidden, but macOS builds use your monthly
     free-minutes allowance (macOS minutes count about 10x), then cost money.
5. Do **not** add a README, .gitignore, or license on GitHub. Create the
   empty repository.

## Step 2 — Push this folder to GitHub

Install Git for Windows from <https://git-scm.com/download/win> if needed.
Then open PowerShell inside this `CamtoPDF-iOS` folder and run:

```powershell
git init
git add .
git commit -m "CamtoPDF iOS app"
git branch -M main
git remote add origin https://github.com/YOUR-USERNAME/CamtoPDF-iOS.git
git push -u origin main
```

Replace `YOUR-USERNAME` with your GitHub username. GitHub will ask you to
sign in in the browser the first time.

## Step 3 — Build the free unsigned IPA

1. On GitHub, open your repository and click the **Actions** tab.
2. The **Build unsigned IPA (AltStore)** workflow also runs automatically on
   every push to `main`. To run it by hand, click its name, then
   **Run workflow**.
3. Wait for the green check mark (a few minutes).
4. Open the finished run and download the **CamtoPDF-unsigned-ipa** artifact.
5. Unzip it. Inside is `CamtoPDF-unsigned.ipa`.

## Step 4 — Install on your iPhone with AltStore (Windows, free)

1. On your Windows PC, install **iTunes** and **iCloud** from Apple's
   website, following the Windows guide at <https://altstore.io>.
2. Download **AltServer** from <https://altstore.io> and install it. It runs
   in the Windows system tray (bottom-right, near the clock).
3. Connect your iPhone to the PC with a USB cable. Unlock the phone and tap
   **Trust** if it asks.
4. In iTunes, turn on **Wi-Fi sync** for your iPhone. This lets AltStore
   refresh the app later without the cable.
5. Click the AltServer tray icon, choose **Install AltStore**, pick your
   iPhone, and sign in with your free Apple ID. (This sign-in happens in
   AltServer on your PC. Do not send this password to anyone.)
6. On the iPhone, open **Settings → General → VPN & Device Management**,
   tap your Apple ID, then tap **Trust**.
7. Turn on Developer Mode: **Settings → Privacy & Security → Developer
   Mode → On**, then restart the phone when it asks.
8. Copy `CamtoPDF-unsigned.ipa` to your iPhone (for example through iCloud
   Drive or the Files app), or keep it on the PC.
9. Open **AltStore** on the iPhone, go to **My Apps**, tap **+**, and choose
   the IPA file. AltStore signs it with your Apple ID and installs CamtoPDF.
10. Keep AltServer running on the PC and keep the phone on the same Wi-Fi.
    AltStore refreshes the app before the 7 days end. If the app stops
    opening, open AltStore and refresh it manually.

## Step 5 — Optional paid route: TestFlight ($99/year)

Only do this if you want TestFlight or the App Store.

1. Join the Apple Developer Program at
   <https://developer.apple.com/programs> ($99/year).
2. In the Apple Developer portal, register the App ID
   `com.esmat.camtopdf`.
3. Create an **Apple Distribution** certificate. This needs a certificate
   signing request (CSR). On Windows you can make one with OpenSSL, then
   download the certificate and export it as a `.p12` file with a password.
4. Create an **App Store** provisioning profile for `com.esmat.camtopdf`
   using that certificate, and download the `.mobileprovision` file.
5. In App Store Connect, create the CamtoPDF app record with bundle ID
   `com.esmat.camtopdf`.
6. In App Store Connect → **Users and Access → Integrations →
   App Store Connect API**, generate an API key with the **App Manager**
   role. Download the `.p8` file (you can download it only once) and note
   the **Key ID** and **Issuer ID**.
7. Convert the three files to base64 text. In PowerShell, for each file run:

   ```powershell
   [Convert]::ToBase64String([IO.File]::ReadAllBytes("FILE-NAME")) | Set-Clipboard
   ```

   This copies the base64 text so you can paste it into GitHub.
8. In your GitHub repository, go to **Settings → Secrets and variables →
   Actions → New repository secret** and add exactly these secrets:

   | Secret name | Value |
   |---|---|
   | `BUILD_CERTIFICATE_BASE64` | base64 of your `.p12` certificate file |
   | `P12_PASSWORD` | the password you set on the `.p12` file |
   | `BUILD_PROVISION_PROFILE_BASE64` | base64 of your `.mobileprovision` file |
   | `KEYCHAIN_PASSWORD` | any password you invent for the temporary build keychain |
   | `APP_STORE_CONNECT_API_KEY_ID` | the API Key ID |
   | `APP_STORE_CONNECT_API_ISSUER_ID` | the Issuer ID |
   | `APP_STORE_CONNECT_API_KEY_BASE64` | base64 of your `AuthKey_....p8` file |

9. Go to **Actions → TestFlight (paid Apple Developer route) →
   Run workflow**. If a secret is missing, the workflow stops and names it.
10. When it finishes, the build appears in App Store Connect → TestFlight
    after Apple processes it. Install it on your iPhone with the TestFlight
    app.

---

## Project facts

- Bundle ID: `com.esmat.camtopdf` (placeholder — change it in
  `CamtoPDF.xcodeproj` build settings if Apple says it is taken; then use
  the same ID everywhere above).
- Minimum iOS: 17.0. iPhone only. Version 1.0.
- No third-party libraries. Camera permission text and the WhatsApp
  URL scheme are in `CamtoPDF/Info.plist`. Pages live in memory only.
