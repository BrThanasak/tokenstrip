# Tokenstrip

See how much of your Claude and GPT (Codex) quota you have used, on the MacBook Touch Bar.

![Tapping Claude on the Touch Bar shows its reset times, tapping back returns, GPT works the same way, and closing the bar leaves a small button that opens it again](images/demo.gif)

The main bar:

![Touch Bar showing Claude at 42% for 5 hours and 78% for the week, and GPT at 18% and 35%](images/bar-en.png)

Tap Claude or GPT to see when each limit resets:

![Touch Bar showing the Claude 5-hour and weekly limits with their reset times](images/detail-en.png)

Close the bar and it shrinks to a small button. It shows the higher of the 5-hour and weekly numbers for each service:

![Small Touch Bar button showing 78% and 35%](images/button-en.png)

Bars turn orange at 75% and red at 90%. There is no menu bar icon and no Dock icon.

*The animation and pictures are illustrations, not recordings. The app's own code draws the buttons, with sample numbers.*

## What you need

- A MacBook Pro with a Touch Bar, on macOS 13 or later
- Apple's Command Line Tools (`xcode-select --install`)
- For Claude: Claude Code, signed in from Terminal (run `claude`, then `/login`)
- For GPT: Codex, used at least once on this Mac

## Install

```sh
git clone https://github.com/BrThanasak/tokenstrip.git
cd tokenstrip
sh build.sh
cp -R Tokenstrip.app /Applications/
open /Applications/Tokenstrip.app
```

In the window, click **Connect** for Claude and GPT. You can also switch between English and Thai, and choose to open it at login. To see the window again, open the app again.

<img src="images/settings-en.png" width="440" alt="Settings window with the language switch, Claude and GPT connections, and Open at login">

The **esc** button on the bar needs Accessibility permission. macOS asks the first time you tap it.

To remove it, turn off **Open at login**, click **Quit**, and delete the app.

## What it reads

- **Claude:** it reads Claude Code's sign-in token from your Mac's Keychain and sends it only to `api.anthropic.com`, to ask for your usage. It does not save or print the token. When the sign-in expires, it runs `claude -p "/usage"` so Claude Code renews it.
- **GPT:** it reads the percentages from Codex's log files in `~/.codex/sessions`. Nothing is sent.

## Before you use it

- This is an unofficial project, not made or endorsed by Anthropic, OpenAI or Apple.
- The Claude part uses your Claude Code sign-in with an undocumented Anthropic address. It may stop working at any time. Check that this use is fine under Anthropic's terms for your account.
- The Touch Bar part uses private macOS functions, so a macOS update can break it.
- GPT numbers are as fresh as your last Codex use on this Mac.
- Tested on one Intel MacBook Pro with macOS 15.

## ภาษาไทย

ดูว่าใช้โควต้า Claude และ GPT (Codex) ไปกี่ % บน Touch Bar ของ MacBook ทั้งรอบ 5 ชั่วโมงและรายสัปดาห์

![Touch Bar ภาษาไทย แสดงโควต้า Claude และ GPT](images/bar-th.png)

ติดตั้งตามคำสั่งในหัวข้อ Install แล้วกด **เชื่อมต่อ** ในหน้าต่างของแอป ตัวเลขในภาพเป็นตัวเลขตัวอย่าง

โปรแกรมนี้ไม่ใช่ของทางการ ส่วนของ Claude ใช้การล็อกอินของ Claude Code ในเครื่อง และส่งไปที่ `api.anthropic.com` เท่านั้น

## License

[MIT](LICENSE)
