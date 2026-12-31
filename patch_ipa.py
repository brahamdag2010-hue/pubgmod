# language: Python 3, file: patch_ipa.py
# Injecteert CheatMenu.dylib + Bypass.dylib in een gedecrypteerde PUBG-IPA,
# hersigneert met je Developer-cert, schrijft pubgm_modded.ipa.
# Vereist: ldid, insert_dylib (brew install ldid insert-dylib), codesign (Xcode),
# een gedecrypteerde IPA, Developer-cert in keychain.

import zipfile, subprocess, shutil, os, sys

IPA_IN   = "pubgm_decrypted.ipa"
IPA_OUT  = "pubgm_modded.ipa"
TWEAK    = "CheatMenu.dylib"
BYPASS   = "Bypass.dylib"
WORK     = "work_ipa"
IDENTITY = os.environ.get("CODESIGN_IDENTITY", "Apple Development")

def run(cmd):
    print("+", " ".join(cmd))
    subprocess.check_call(cmd)

def unzip():
    if os.path.exists(WORK):
        shutil.rmtree(WORK)
    with zipfile.ZipFile(IPA_IN) as z:
        z.extractall(WORK)

def inject(app_dir, dylib):
    if not os.path.exists(dylib):
        print("skip (niet gevonden):", dylib); return
    fw = os.path.join(app_dir, "Frameworks")
    os.makedirs(fw, exist_ok=True)
    dst = os.path.join(fw, os.path.basename(dylib))
    shutil.copy(dylib, dst)
    run(["ldid", "-S", dst])
    main_bin = os.path.join(app_dir, "PUBGM")
    if not os.path.exists(main_bin):
        print("PUBGM binary niet gevonden op", main_bin); sys.exit(1)
    run(["insert_dylib", f"@executable_path/Frameworks/{os.path.basename(dylib)}",
         main_bin, main_bin + ".tmp", "--inplace"])
    os.replace(main_bin + ".tmp", main_bin)

def resign(app_dir):
    run(["codesign", "--force", "--deep", "--sign", IDENTITY, app_dir])

def rezip():
    with zipfile.ZipFile(IPA_OUT, "w", zipfile.ZIP_DEFLATED) as z:
        for root, _, files in os.walk(WORK):
            for f in files:
                full = os.path.join(root, f)
                z.write(full, os.path.relpath(full, WORK))

if __name__ == "__main__":
    if not os.path.exists(IPA_IN):
        print("IPA niet gevonden:", IPA_IN); sys.exit(1)
    unzip()
    app = os.path.join(WORK, "Payload", "PUBGM.app")
    if not os.path.isdir(app):
        print("PUBGM.app niet gevonden in Payload/ — check IPA_IN"); sys.exit(1)
    inject(app, TWEAK)
    inject(app, BYPASS)
    resign(app)
    rezip()
    print("done:", IPA_OUT)
