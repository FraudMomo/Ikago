#!/bin/zsh
# Build and run deterministic feature checks without using the personal profile.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
server_pid=""
cleanup() {
    if [[ -n "$server_pid" ]]; then kill "$server_pid" 2>/dev/null || true; fi
    rm -rf "$work"
}
trap cleanup EXIT
mkdir -p "$work/fixtures"
cat > "$work/fixtures/index.html" <<'HTML'
<!doctype html><title>Ikago fixture</title><link rel="icon" href="/icon.svg"><h1>Browser feature fixture</h1>
HTML
cat > "$work/fixtures/icon.svg" <<'SVG'
<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32"><rect width="32" height="32" fill="green"/></svg>
SVG
cat > "$work/fixtures/find.html" <<'HTML'
<!doctype html><title>Find fixture</title><p>apple banana Apple</p><p>pineapple</p><div style="height:3000px"></div><p>apple at the end</p>
HTML
cat > "$work/fixtures/source.html" <<'HTML'
<!doctype html>
<html><head><title>Source fixture</title>
<script>document.title = "script-ran"; document.addEventListener("DOMContentLoaded", () => document.body.insertAdjacentHTML("beforeend", "<p id=added>added-by-script</p>"))</script>
</head><body><!-- source-comment-marker --><p class="note" data-x='1'>source-body-marker &amp; more</p></body></html>
HTML
cat > "$work/fixtures/print.html" <<'HTML'
<!doctype html><title>Print fixture</title>
<style>body{font:16px/1.5 -apple-system,sans-serif;margin:24px}header{background:#2b6cb0;color:#fff;padding:16px;border-radius:8px}
section{margin:24px 0}section:nth-of-type(even){background:#fef3c7;padding:12px;border-radius:8px}h2{margin:0 0 8px}</style>
<header><h1>Print fixture</h1><p>A page long enough for several sheets of paper, with colored blocks.</p></header>
<script>
for (let i = 1; i <= 14; i++) {
  document.body.insertAdjacentHTML('beforeend', '<section><h2>Section ' + i + '</h2><p>' + 'Paragraph of words that wraps across the page and gives the layout something to do. '.repeat(9) + '</p></section>')
}
</script>
HTML
cat > "$work/fixtures/unread.html" <<'HTML'
<!doctype html><title>Test</title><p>Unread badge fixture</p>
HTML
cat > "$work/fixtures/watch.html" <<'HTML'
<!doctype html><title>Watch fixture</title><p id="text" style="white-space:pre-wrap"></p>
<script>
localStorage.setItem('watchloads', String(Number(localStorage.getItem('watchloads') || 0) + 1))
document.getElementById('text').textContent = localStorage.getItem('watchtext') || 'first version'
</script>
HTML
cat > "$work/fixtures/focus.html" <<'HTML'
<!doctype html><title>New tab focus fixture</title><input id="site-focus" autofocus><script>addEventListener('load', () => setTimeout(() => document.getElementById('site-focus').focus(), 100));</script>
HTML
cat > "$work/fixtures/links.html" <<'HTML'
<!doctype html><title>Link fixture</title><style>a,button{display:block;margin:30px;padding:15px}</style>
<a id="normal" href="/middle-target"><span>Middle click link</span></a>
<a id="blank" href="/middle-blank" target="_blank">Blank link</a>
<button id="popup" onclick="window.open('/popup.html','ikago-popup-fixture')">Popup</button>
HTML
cat > "$work/fixtures/login.html" <<'HTML'
<!doctype html><title>Login fixture</title><style>input{display:block;margin:12px;width:220px}</style>
<form id="signin"><input id="username" name="username" autocomplete="username"><input id="password" type="password"></form>
<form id="step"><input id="identifier" type="email" name="identifier"></form>
<form id="news"><input id="newsletter-name" name="name"><input id="newsletter-email" type="email" name="email"></form>
<input id="search" type="search" name="user-search">
<form id="placeholder-step"><input id="contact" placeholder="Email or phone"><button type="button">Next</button></form>
<input id="growing" type="password" style="display:block;margin:12px;width:30px">
<div id="component"></div>
<dialog id="modal"><form><input id="modal-password" type="password"></form></dialog>
<script>
const shadow = document.getElementById('component').attachShadow({ mode: 'open' })
const inner = document.createElement('input')
inner.id = 'shadow-password'; inner.type = 'password'; inner.style = 'display:block;margin:12px;width:220px'
shadow.append(inner)
</script>
HTML
cat > "$work/fixtures/app-links.html" <<'HTML'
<!doctype html><title>App link fixture</title><a id="popup" href="fixtureapp://open/popup" target="_blank">Open in app</a>
HTML
cat > "$work/fixtures/app-frame.html" <<'HTML'
<!doctype html><title>App frame fixture</title><iframe src="about:blank" style="display:none"></iframe>
HTML
cat > "$work/fixtures/assistant-a.html" <<'HTML'
<!doctype html><title>Assistant fixture A</title><article><h1>Zebras</h1><p>Zebra marker alpha: zebras are striped grazers of the African savanna.</p></article>
HTML
cat > "$work/fixtures/assistant-b.html" <<'HTML'
<!doctype html><title>Assistant fixture B</title><main><h1>Giraffes</h1><p>Giraffe marker beta: giraffes are the tallest land animals.</p></main>
HTML
{
    print '<!doctype html><title>Assistant long fixture</title><main><p>Opening line of a very long page.</p>'
    for i in {1..150}; do print "<p>Paragraph $i has plenty of ordinary words to fill the page well past what the model can read.</p>"; done
    print '<p>Closing line of a very long page.</p></main>'
} > "$work/fixtures/assistant-long.html"
cp -R scripts/fixtures/home-photo "$work/fixtures/home-photo"
cp -R scripts/fixtures/live-folders "$work/fixtures/live-folders"
for fixture in middle-target middle-blank popup.html; do
    print '<!doctype html><title>Target fixture</title><h1>Target</h1>' > "$work/fixtures/$fixture"
done
python3 scripts/browser-fixture-server.py "$work/fixtures" "$work/port" > "$work/server.log" 2>&1 &
server_pid=$!
for attempt in {1..100}; do
    [[ -s "$work/port" ]] && break
    sleep 0.05
done
port="$(cat "$work/port")"
python3 scripts/build.py --flavor debug --jobs 4 > /dev/null
run_checks() {
    local launch_log="$IKAGO_TEST_PROFILE.log"
    local app="${1:-$PWD/build/debug/Ikago.app}"
    local -a launch=(open -n -W -g --stdout "$launch_log" --stderr "$launch_log.err"
        --env IKAGO_TEST_MODE=1 --env "IKAGO_TEST_PROFILE=$IKAGO_TEST_PROFILE"
        --env "IKAGO_TEST_ACTIONS=$IKAGO_TEST_ACTIONS")
    if [[ -n "${IKAGO_TEST_AUTO_APPROVE:-}" ]]; then
        launch+=(--env "IKAGO_TEST_AUTO_APPROVE=$IKAGO_TEST_AUTO_APPROVE")
    fi
    if [[ -n "${IKAGO_TEST_STORAGE_UUID:-}" ]]; then
        launch+=(--env "IKAGO_TEST_STORAGE_UUID=$IKAGO_TEST_STORAGE_UUID")
    fi
    "${launch[@]}" "$app"
    cat "$launch_log" "$launch_log.err" >> "$work/checks.log"
    if ! grep -qx 'IKTEST exit' "$launch_log"; then
        cat "$launch_log" "$launch_log.err" >&2
        print -u2 "Ikago exited before finishing ${IKAGO_TEST_PROFILE:t}."
        return 1
    fi
}
IKAGO_TEST_MODE=1 IKAGO_TEST_AUTO_APPROVE=1 IKAGO_TEST_PROFILE="$work/profile" \
IKAGO_TEST_ACTIONS="open:http://127.0.0.1:$port/;wait:2;new:http://127.0.0.1:$port/?second;wait:2;chromechecks;featurechecks;importchecks;storebridgechecks;downloadchecks:http://127.0.0.1:$port;tabanimationchecks;securitychecks:http://127.0.0.1:$port;privacychecks:http://127.0.0.1:$port;defaultbrowserchecks;autocompletechecks;addresstypingchecks;safariscanchecks;shiftpeekchecks:http://127.0.0.1:$port;pagegrabchecks:http://127.0.0.1:$port;extensionaccesschecks:http://127.0.0.1:$port;tabplacementchecks;attentionchecks:http://127.0.0.1:$port;railhoverchecks;edgepeekchecks;permissionchecks;screensharechecks:http://127.0.0.1:$port;tabrowscrollchecks;findchecks:http://127.0.0.1:$port;sidebarmotionchecks:http://127.0.0.1:$port;spacemovechecks;chromiumremovalchecks;historystorechecks;viewsourcechecks:http://127.0.0.1:$port;signinchecks:http://127.0.0.1:$port;printchecks:http://127.0.0.1:$port;findtabschecks:http://127.0.0.1:$port;readinglistchecks:http://127.0.0.1:$port;parserfuzzchecks;mediaparserchecks;importexportchecks;topbargroupchecks;groupnewtabchecks;startpagechecks;homegreetingchecks;linkstatuschecks;nestedgroupchecks;outlinechecks;outlinedragchecks;raildragchecks;outlinedropchecks;raildropchecks;outlinestresschecks;railstresschecks;pinsabovegridchecks;chromelayoutchecks;toolpinchecks;shortcutchecks;middleclickchecks:http://127.0.0.1:$port;passwordautofillchecks:http://127.0.0.1:$port;agentchecks:http://127.0.0.1:$port;agentgroupchecks:http://127.0.0.1:$port;passwordsavechecks:http://127.0.0.1:$port;passwordstrongchecks:http://127.0.0.1:$port;autofillchecks:http://127.0.0.1:$port;pagetoolchecks:http://127.0.0.1:$port;newtabfocuschecks:http://127.0.0.1:$port;applinkchecks:http://127.0.0.1:$port;homephotochecks:http://127.0.0.1:$port/home-photo;sizingchecks;hiddenreachchecks;spaceswipechecks:http://127.0.0.1:$port;transitionchecks;overlayhoverchecks;noteschecks:http://127.0.0.1:$port;livefolderchecks:http://127.0.0.1:$port/live-folders;assistantchatchecks:http://127.0.0.1:$port;watchchecks:http://127.0.0.1:$port;resourcechecks:http://127.0.0.1:$port/;chatschecks;pagekeychecks;quit" \
    run_checks
# Split fixtures exercise native pane controls in a separate window/profile so their
# temporary tab/session state cannot influence the long-running chrome geometry fixtures.
IKAGO_TEST_MODE=1 IKAGO_TEST_PROFILE="$work/split-profile" \
IKAGO_TEST_ACTIONS="glass:off;page:settings;wait:1;engine:chromium;wait:1;engine:webkit;wait:1;glass:on;wait:1;engine:chromium;wait:1;engine:webkit;wait:1;downloadpopupchecks;extensionstoragechecks;faviconappearancechecks;faviconstabilitychecks;sidebarinteractionchecks;tabreorderingchecks;essentialschecks;bookmarknavigationchecks;protectedaddresschecks;bookmarkbarchecks;bookmarkschecks;splitinteractionchecks;panebarchecks;quit" \
    run_checks
IKAGO_TEST_MODE=1 IKAGO_TEST_PROFILE="$work/background-profile" \
IKAGO_TEST_ACTIONS="backgroundtabchecks:http://127.0.0.1:$port;quit" \
    run_checks
# Typing straight after ⌘T/⌘L keeps every letter, in both address styles; each of the rail's drawn traffic lights
# works: Minimize, Full Screen, then (in its own run, as it quits the app) Close.
IKAGO_TEST_MODE=1 IKAGO_TEST_PROFILE="$work/typing-profile" \
IKAGO_TEST_ACTIONS="spacecapsulechecks;open:http://127.0.0.1:$port/;wait:2;addressstyle:floating;wait:1;typefast:new,0;addressstyle:integrated;wait:1;typefast:current,0;layout:sidebar;rail;wait:1;railhit:click;wait:1;railhit:zoom;quit" \
    run_checks
IKAGO_TEST_MODE=1 IKAGO_TEST_PROFILE="$work/close-profile" \
IKAGO_TEST_ACTIONS="wait:2;layout:sidebar;rail;wait:1;railhit:close;wait:2;quit" \
    run_checks
# Docked DevTools on a Chromium page. Chromium starts only when the saved default engine needs it: one launch
# chooses it, the next one docks DevTools and drags, resizes and moves it.
IKAGO_TEST_MODE=1 IKAGO_TEST_PROFILE="$work/devtools-profile" \
IKAGO_TEST_ACTIONS="engine:chromium;wait:1;quit" \
    run_checks
IKAGO_TEST_MODE=1 IKAGO_TEST_PROFILE="$work/devtools-profile" \
IKAGO_TEST_ACTIONS="new:http://127.0.0.1:$port/;wait:5;devtoolsdockchecks;quit" \
    run_checks
# The Print card's pages and printing on Chromium: the same checks as the WebKit run above, in a profile that chose it.
IKAGO_TEST_MODE=1 IKAGO_TEST_PROFILE="$work/print-profile" \
IKAGO_TEST_ACTIONS="engine:chromium;wait:1;quit" \
    run_checks
IKAGO_TEST_MODE=1 IKAGO_TEST_PROFILE="$work/print-profile" \
IKAGO_TEST_ACTIONS="new:http://127.0.0.1:$port/print.html;wait:5;printchecks:http://127.0.0.1:$port;quit" \
    run_checks
# Feature batch: encrypted notes, manual unloading, layout placement and fullscreen restores.
IKAGO_TEST_MODE=1 IKAGO_TEST_PROFILE="$work/feature-batch-profile" \
IKAGO_TEST_ACTIONS="featurebatchchecks;pinassistantchecks;glasslevelchecks;quit" \
    run_checks
# Website data across a relaunch. Give the test copy its own bundle ID so WebKit's on-disk
# stores are separate from the installed app's storage, including any app-group symlink.
storage_app="$work/Ikago Storage Checks.app"
ditto "$PWD/build/debug/Ikago.app" "$storage_app"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier app.ikago.browser.storage-checks' "$storage_app/Contents/Info.plist"
codesign --force --sign - --timestamp=none --preserve-metadata=entitlements "$storage_app"
storage_uuid="$(uuidgen)"
for phase in write read; do
    IKAGO_TEST_MODE=1 IKAGO_TEST_STORAGE_UUID="$storage_uuid" IKAGO_TEST_PROFILE="$work/persistence-$phase" \
    IKAGO_TEST_ACTIONS="wait:2;datapersistencechecks:$phase|http://127.0.0.1:$port;quit" \
        run_checks "$storage_app"
done
cat "$work/checks.log"
if ! grep -q 'pinassistantchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'featurebatchchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'glasslevelchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'devtoolsdockchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'featurechecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'chromechecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'importchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'splitinteractionchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'backgroundtabchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'downloadpopupchecks PASS failures=0' "$work/checks.log" \
    || [[ $(grep -c 'typefast .* query=google' "$work/checks.log") -ne 2 ]] \
    || ! grep -q 'railhit minimized=true' "$work/checks.log" \
    || ! grep -q 'railhit zoom fullscreen=true' "$work/checks.log" \
    || ! grep -q 'railhit close .*visible=false' "$work/checks.log" \
    || ! grep -q 'extensionstoragechecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'faviconappearancechecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'faviconstabilitychecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'panebarchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'sidebarinteractionchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'tabreorderingchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'essentialschecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'bookmarknavigationchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'bookmarkbarchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'bookmarkschecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'protectedaddresschecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'tabanimationchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'pinsabovegridchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'chromelayoutchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'toolpinchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'securitychecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'privacychecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'historystorechecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'viewsourcechecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'signinchecks PASS failures=0' "$work/checks.log" \
    || [[ $(grep -c 'printchecks PASS failures=0' "$work/checks.log") -ne 2 ]] \
    || ! grep -q 'groupnewtabchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'homegreetingchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'linkstatuschecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'findtabschecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'readinglistchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'defaultbrowserchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'autocompletechecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'tabplacementchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'middleclickchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'attentionchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'spacecapsulechecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'passwordautofillchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'pagegrabchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'passwordsavechecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'pagetoolchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'screensharechecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'newtabfocuschecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'sizingchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'hiddenreachchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'spaceswipechecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'transitionchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'overlayhoverchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'noteschecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'watchchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'resourcechecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'assistantchatchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'livefolderchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'chatschecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'pagekeychecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'applinkchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'importaccesschecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'tabgroupchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'nestedgroupchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'IKTEST importexportchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'IKTEST parserfuzzchecks PASS' "$work/checks.log" \
    || ! grep -q 'IKTEST mediaparserchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'shortcutchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'downloadchecks PASS failures=0' "$work/checks.log" \
    || ! grep -q 'datapersistencechecks write PASS failures=0' "$work/checks.log" \
    || ! grep -q 'datapersistencechecks read PASS failures=0' "$work/checks.log" \
    || ! grep -q 'storebridgechecks PASS failures=0' "$work/checks.log" \
    || grep -q 'IKTEST.*FAIL' "$work/checks.log"; then
    grep -E 'IKTEST.*(FAIL|failures=[1-9])' "$work/checks.log" >&2 || true
    print -u2 'Browser feature checks failed (a suite above failed, or one did not report).'
    exit 1
fi
print 'All browser feature checks passed.'
