#!/usr/bin/env python3
# EYAD TECH sales bot: order -> receipt -> admin approves -> account + link. Standard library only.
import datetime, getpass, html, importlib.util, json, os, subprocess, sys, time, urllib.request

DIR = "/etc/eyadsales"
CFG, DB = DIR + "/config.json", DIR + "/db.json"
CORE = "/usr/local/bin/eyadtech-core.py"
DOMAIN_FILE = "/etc/eyadtech_domain"
PLANS = {"30": (20, 2), "60": (30, 3), "90": (40, 4)}          # days: (dh, $)
PAY = {"cash": "كاش بلوس", "cih": "CIH بنك", "brid": "بريد بنك",
       "atw": "التجاري وفا بنك", "bin": "Binance", "pp": "PayPal"}
TYPES = {"vless": "V2Ray", "ssh": "SSH"}
NOTICE = """📢 إعلان مهم لجميع المشتركين

باش نحافظو على جودة الاتصال ونضمنو الاستقرار والسرعة فجميع السيرفرات، كنخبروكم أنه تم رسمياً تفعيل نظام المراقبة التلقائية للاتصال.

🔹 كل حساب (كونفيغ) مخصص لجهاز واحد فقط.

🚫 إلا تم استعمال نفس الكونفيغ فكثر من جهاز فنفس الوقت، النظام غادي يوقف الحساب تلقائياً.

⚠️ المرجو من جميع المشتركين يحتافظو بالكونفيغ ديالهم وما يشاركوه مع حتى واحد، باش يتفاداو توقيف الاشتراك ديالهم.

شكراً على تفهمكم وثقتكم وتعاونكم الدائم ❤️"""


def load(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except FileNotFoundError:
        return default


def save(path, data):
    with open(path + ".tmp", "w") as f:
        os.chmod(path + ".tmp", 0o600)
        json.dump(data, f, ensure_ascii=False)
    os.replace(path + ".tmp", path)


def api(method, **params):
    req = urllib.request.Request("https://api.telegram.org/bot%s/%s" % (cfg["token"], method),
                                 json.dumps(params).encode(), {"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=70) as r:
        return json.load(r)["result"]


def say(chat, text, rows=None):
    p = {"chat_id": chat, "text": text, "parse_mode": "HTML"}
    if rows:
        p["reply_markup"] = {"inline_keyboard": [[{"text": t, "callback_data": d} for t, d in r] for r in rows]}
    try:
        api("sendMessage", **p)
    except Exception as e:
        print("send failed:", type(e).__name__, flush=True)


def today():
    return datetime.date.today()


def later(current, days):
    base = max(today(), datetime.date.fromisoformat(current)) if current else today()
    return (base + datetime.timedelta(days=days)).isoformat()


def menu(chat):
    rows = [[("%s يوم · %d درهم / %d$" % (d, *p), "plan:" + d)] for d, p in PLANS.items()]
    for key, a in db["accounts"].items():
        if a["chat"] == chat:
            rows.append([("🔄 جدد %s (%s)" % (a["name"], a["until"]), "renew:" + key)])
    say(chat, "مرحبا بيك فـ <b>EYAD TECH</b> 👋\nاختار العرض:", rows)


def button(chat, data):
    act, _, arg = data.partition(":")
    draft = db["drafts"].setdefault(str(chat), {})
    if act in ("ok", "no") and chat == cfg["admin"]:
        return decide(arg, act == "ok")
    if act == "plan" and arg in PLANS:
        draft.clear()
        draft["days"] = arg
        say(chat, "اختار النوع:", [[(n, "type:" + k)] for k, n in TYPES.items()])
    elif act == "renew" and db["accounts"].get(arg, {}).get("chat") == chat:
        draft.clear()
        draft["renew"] = arg
        say(chat, "مدة التجديد:", [[("%s يوم · %d درهم" % (d, p[0]), "days:" + d)] for d, p in PLANS.items()])
    elif act == "type" and arg in TYPES and "days" in draft:
        draft["type"] = arg
        ask_pay(chat)
    elif act == "days" and arg in PLANS and "renew" in draft:
        draft["days"] = arg
        ask_pay(chat)
    elif act == "pay" and arg in PAY and "days" in draft:
        info = cfg["pay"].get(arg)
        if not info:
            return say(chat, "هاد الطريقة ما متوفراش دابا، اختار وحدة أخرى.")
        draft["pay"] = arg
        dh, usd = PLANS[draft["days"]]
        price = "%d$" % usd if arg in ("bin", "pp") else "%d درهم" % dh
        say(chat, "<b>%s</b>\nالثمن: <b>%s</b>\n<code>%s</code>\n\nمن بعد الخلاص صيفط هنا <b>صورة التوصيل</b>."
            % (PAY[arg], price, html.escape(info)))


def ask_pay(chat):
    say(chat, "طريقة الدفع:", [[(n, "pay:" + k)] for k, n in PAY.items() if k in cfg["pay"]]
        or [[("ما كاينة حتى طريقة دابا", "none")]])


def receipt(msg):
    chat = msg["chat"]["id"]
    draft = db["drafts"].get(str(chat), {})
    if "pay" not in draft:
        return menu(chat)
    if any(o["chat"] == chat and o["state"] == "pending" for o in db["orders"].values()):
        return say(chat, "عندك طلب كيتسنى الموافقة، صبر شوية 🙏")
    db["seq"] += 1
    oid = str(db["seq"])
    who = msg.get("from", {})
    caption = "🧾 طلب #%s\n%s (@%s)\n%s يوم · %s · %s" % (
        oid, who.get("first_name", ""), who.get("username", "-"), draft["days"], PAY[draft["pay"]],
        "تجديد " + draft["renew"] if "renew" in draft else TYPES[draft["type"]])
    api("copyMessage", chat_id=cfg["admin"], from_chat_id=chat, message_id=msg["message_id"], caption=caption,
        reply_markup={"inline_keyboard": [[{"text": "✅ موافقة", "callback_data": "ok:" + oid},
                                           {"text": "❌ رفض", "callback_data": "no:" + oid}]]})
    db["orders"][oid] = dict(draft, chat=chat, state="pending")
    db["drafts"].pop(str(chat), None)
    say(chat, "وصلنا التوصيل ✅ غادي يتراجع ويوصلك الكونفيغ.")


def config_text(a):
    with open(DOMAIN_FILE) as f:
        host = f.read().strip()
    if a["type"] == "vless":
        body = "vless://%s@%s:443?encryption=none&security=tls&sni=%s&type=ws&host=%s&path=%%2Fvless#%s" % (
            a["secret"], host, host, host, a["name"])
    else:
        body = "Host: %s\nPort: 22\nUser: %s\nPass: %s" % (host, a["name"], a["secret"])
    return "✅ <b>الكونفيغ ديالك</b> (صالح حتى %s)\n\n<code>%s</code>" % (a["until"], html.escape(body))


def decide(oid, approved):
    order = db["orders"].get(oid)
    if not order or order["state"] != "pending":
        return say(cfg["admin"], "الطلب #%s سبق وتعالج." % oid)
    chat, days = order["chat"], int(order["days"])
    if not approved:
        order["state"] = "rejected"
        say(chat, "❌ ما تأكدش الخلاص. إلا كان غلط، تواصل مع الدعم.")
        return say(cfg["admin"], "تم رفض الطلب #" + oid)
    order["state"] = "processing"      # saved first: a crash must never create two accounts
    save(DB, db)
    try:
        if "renew" in order:
            key = order["renew"]
            a = db["accounts"][key]
            core.renew(a["type"], a["name"], days)
            a["until"] = later(a["until"], days)
            a.pop("reminded", None)
        else:
            core.PLANS["sale"] = ("sale", days)
            proto, name, secret = core.create_account(order["type"], "sale")
            key = proto + ":" + name
            a = db["accounts"][key] = {"chat": chat, "type": proto, "name": name,
                                       "secret": secret, "until": later(None, days)}
    except Exception as e:
        order["state"] = "pending"
        return say(cfg["admin"], "⚠️ الطلب #%s ما دازش: %s\nعاود برك على موافقة من بعد ما تصلح المشكل."
                   % (oid, html.escape(str(e) or type(e).__name__)))
    order["state"], order["account"] = "done", key
    save(DB, db)
    say(chat, config_text(a))
    say(chat, NOTICE)
    say(cfg["admin"], "✅ الطلب #%s: %s حتى %s" % (oid, a["name"], a["until"]))


def remind():
    for a in db["accounts"].values():
        left = (datetime.date.fromisoformat(a["until"]) - today()).days
        if 0 <= left <= 3 and not a.get("reminded"):
            say(a["chat"], "⏰ الاشتراك <b>%s</b> غادي يسالي فـ %s. صيفط /start باش تجدد." % (a["name"], a["until"]))
            a["reminded"] = True


def handle(u):
    if "callback_query" in u:
        q = u["callback_query"]
        try:
            api("answerCallbackQuery", callback_query_id=q["id"])
        except Exception:
            pass
        return button(q["from"]["id"], q.get("data", ""))
    msg = u.get("message", {})
    if msg.get("chat", {}).get("type") != "private":
        return
    if "photo" in msg or "document" in msg:
        return receipt(msg)
    menu(msg["chat"]["id"])


def setup():
    if os.geteuid() != 0 or not os.path.exists(CORE):
        sys.exit("Run as root on a server where install.sh is already installed.")
    os.makedirs(DIR, 0o700, exist_ok=True)
    old = load(CFG, {})
    token = getpass.getpass("NEW bot token (not the admin bot): ").strip() or old.get("token", "")
    admin = int(input("Your Telegram chat ID: ").strip() or old.get("admin", 0))
    pay = old.get("pay", {})
    for key, name in PAY.items():
        value = input("Payment details for %s (empty = keep/skip): " % key).strip()
        if value:
            pay[key] = value
    save(CFG, {"token": token, "admin": admin, "pay": pay})
    target = DIR + "/eyad_sales_bot.py"
    if os.path.abspath(__file__) != target:
        with open(__file__, "rb") as src, open(target, "wb") as dst:
            dst.write(src.read())
    with open("/etc/systemd/system/eyad-sales.service", "w") as f:
        f.write("[Unit]\nDescription=EYAD TECH sales bot\nAfter=network-online.target\n\n[Service]\n"
                "ExecStart=/usr/bin/python3 %s\nRestart=always\nRestartSec=5\n\n"
                "[Install]\nWantedBy=multi-user.target\n" % target)
    subprocess.run(["systemctl", "daemon-reload"], check=True)
    subprocess.run(["systemctl", "enable", "eyad-sales"], check=True)
    subprocess.run(["systemctl", "restart", "eyad-sales"], check=True)
    print("Done. Open your new bot and send /start.")


def run():
    global cfg, db, core
    cfg = load(CFG, None)
    db = load(DB, {"seq": 0, "offset": 0, "drafts": {}, "orders": {}, "accounts": {}})
    spec = importlib.util.spec_from_file_location("core", CORE)
    core = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(core)
    while True:
        try:
            for u in api("getUpdates", offset=db["offset"], timeout=50):
                db["offset"] = u["update_id"] + 1
                try:
                    handle(u)
                except Exception as e:
                    print("update failed:", type(e).__name__, e, flush=True)
                save(DB, db)
            remind()
            save(DB, db)
        except Exception as e:
            print("poll failed:", type(e).__name__, flush=True)
            time.sleep(10)


if __name__ == "__main__":
    setup() if "--install" in sys.argv else run()
