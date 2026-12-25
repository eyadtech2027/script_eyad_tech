#!/usr/bin/env python3
# EYAD TECH sales bot: order -> receipt -> admin approves -> account + config sent to the customer.
# Python 3, standard library only. Delivery formats live in /etc/eyadsales/templates.json.
import datetime, getpass, html, importlib.util, json, os, subprocess, sys, time, urllib.request

DIR = "/etc/eyadsales"
CFG, DB, TPL = DIR + "/config.json", DIR + "/db.json", DIR + "/templates.json"
CORE = "/usr/local/bin/eyadtech-core.py"
DOMAIN_FILE = "/etc/eyadtech_domain"
UNIT = "/etc/systemd/system/eyad-sales.service"

PLANS = {"30": (20, 2), "60": (30, 3), "90": (40, 4)}      # days: (dirhams, usd)
PAY = {"cash": "كاش بلوس", "cih": "CIH بنك", "brid": "بريد بنك",
       "atw": "التجاري وفا بنك", "bin": "Binance", "pp": "PayPal"}
USD_PAY = ("bin", "pp")                                     # these methods are priced in $
TYPES = {"vless": "V2Ray", "ssh": "SSH"}
APPS = ["HTTP Custom", "Dark Tunnel", "NPV Tunnel", "NetMod"]

# Written to templates.json on --install only when the file does not exist yet.
# {host}, {user}, {secret}, {until} are filled at delivery time. [host], [lf], [crlf] are left
# untouched because the SSH apps read them themselves.
DEFAULT_TEMPLATES = {
    "vless": "vless://{secret}@104.18.37.127:443?encryption=none&security=tls&sni={host}"
             "&type=ws&host={host}&path=%2Fvless#{user}",
    "ssh": {app: {
        "ws": "{host}:80@{user}:{secret}",
        "payload": "GET /cdn-cgi HTTP/1.1 [lf]Host:dev-guest-cf.pscp.tv[lf][lf]ACL / HTTP/1.1 [lf]Host: [host] "
                   "[crlf]Connection:[lf]Upgrade: Websocket[lf][lf]",
        "proxy": "guest-cf.pscp.tv:8080",
        "ssl": "{host}:443@{user}:{secret}",
        "sni": "google.com",
    } for app in APPS},
}

NOTICE = """📢 إعلان مهم لجميع المشتركين

باش نحافظو على جودة الاتصال ونضمنو الاستقرار والسرعة فجميع السيرفرات، كنخبروكم أنه تم رسمياً تفعيل نظام المراقبة التلقائية للاتصال.

🔹 كل حساب (كونفيغ) مخصص لجهاز واحد فقط.

🚫 إلا تم استعمال نفس الكونفيغ فكثر من جهاز فنفس الوقت، النظام غادي يوقف الحساب تلقائياً.

⚠️ المرجو من جميع المشتركين يحتافظو بالكونفيغ ديالهم وما يشاركوه مع حتى واحد، باش يتفاداو توقيف الاشتراك ديالهم.

شكراً على تفهمكم وثقتكم وتعاونكم الدائم ❤️"""


# ---------- storage ----------

def load(path, default):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        return default          # any other error (corrupt file) is raised on purpose: never reset real data


def save(path, data):
    # Atomic write: private PID-named temp file, fsync, then rename over the target.
    tmp = "%s.%d.tmp" % (path, os.getpid())
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        os.fchmod(f.fileno(), 0o600)
        json.dump(data, f, ensure_ascii=False)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)


# ---------- telegram ----------

def api(method, **params):
    req = urllib.request.Request("https://api.telegram.org/bot%s/%s" % (cfg["token"], method),
                                 json.dumps(params).encode(), {"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=70) as r:
        body = json.load(r)
    if not body.get("ok"):
        raise RuntimeError(body.get("description", method))
    return body["result"]


def say(chat, text, rows=None):
    p = {"chat_id": chat, "text": text, "parse_mode": "HTML", "disable_web_page_preview": True}
    if rows:
        p["reply_markup"] = {"inline_keyboard": [[{"text": t, "callback_data": d} for t, d in r] for r in rows]}
    try:
        api("sendMessage", **p)
    except Exception as e:
        print("send failed:", type(e).__name__, flush=True)


# ---------- helpers ----------

def today():
    return datetime.date.today()


def later(current, days):
    base = max(today(), datetime.date.fromisoformat(current)) if current else today()
    return (base + datetime.timedelta(days=days)).isoformat()


def active(a):
    return a["until"] >= today().isoformat()


def ready(d):
    """True when a draft has everything needed before the payment step."""
    if "days" not in d:
        return False
    if "renew" in d or d.get("type") == "vless":
        return True
    return d.get("type") == "ssh" and "app" in d


def label(d):
    if "renew" in d:
        return "تجديد " + d["renew"]
    if d.get("type") == "ssh":
        return "SSH · " + d.get("app", "")
    return TYPES.get(d.get("type"), "?")


def host():
    try:
        with open(DOMAIN_FILE, encoding="utf-8") as f:
            value = f.read().strip()
    except FileNotFoundError:
        value = ""
    if not value:
        raise RuntimeError("ملف الدومين %s خاوي" % DOMAIN_FILE)
    return value


def fill(text, a, h):
    return (text.replace("{host}", h).replace("{user}", a["name"])
            .replace("{secret}", a["secret"]).replace("{until}", a["until"]))


def config_text(a):
    h = host()
    if a["type"] == "vless":
        link = html.escape(fill(tpl["vless"], a, h))
        return "✅ <b>الكونفيغ ديالك</b> (صالح حتى %s)\n\n<code>%s</code>" % (a["until"], link)
    app = a.get("app") or APPS[0]
    t = tpl["ssh"][app]
    blocks = [("🔹 السيرفر WS (80):", t["ws"]), ("🔹 البيلود:", t["payload"]),
              ("🔹 البروكسي:", t["proxy"]), ("🔹 السيرفر SSL (443):", t["ssl"]), ("🔹 SNI:", t["sni"])]
    out = ["✅ <b>الكونفيغ ديالك · %s</b> (صالح حتى %s)" % (html.escape(app), a["until"])]
    for title, value in blocks:
        out.append("%s\n<code>%s</code>" % (title, html.escape(fill(value, a, h))))
    return "\n\n".join(out)


def send_config(chat, a):
    try:
        say(chat, config_text(a))
        return True
    except Exception as e:
        print("config failed:", type(e).__name__, e, flush=True)
        say(cfg["admin"], "⚠️ ما قدرتش نصيفط كونفيغ %s: %s" % (html.escape(a["name"]), html.escape(str(e))))
        return False


# ---------- customer flow ----------

def menu(chat):
    rows = [[("%s يوم · %d درهم / %d$" % (d, *p), "plan:" + d)] for d, p in PLANS.items()]
    rows.append([("🔐 حساباتي", "mine")])
    say(chat, "مرحبا بيك فـ <b>EYAD TECH</b> 👋\nاختار العرض:", rows)


def mine(chat):
    rows = [[("📄 %s · %s" % (a["name"], a["until"]), "acc:" + k), ("🔄 جدد", "renew:" + k)]
            for k, a in db["accounts"].items() if a["chat"] == chat]
    if not rows:
        return say(chat, "ما عندكش حساب دابا.", [[("🏠 الرئيسية", "menu")]])
    rows.append([("🏠 الرئيسية", "menu")])
    say(chat, "🔐 <b>حساباتي</b>\nاختار الحساب:", rows)


def ask_pay(chat):
    rows = [[(n, "pay:" + k)] for k, n in PAY.items() if k in cfg["pay"]]
    if not rows:
        return say(chat, "ما كاينة حتى طريقة دابا.", [[("🏠 الرئيسية", "menu")]])
    say(chat, "طريقة الدفع:", rows)


def button(chat, data):
    act, _, arg = data.partition(":")
    draft = db["drafts"].setdefault(str(chat), {})

    if act in ("ok", "no") and chat == cfg["admin"]:
        return decide(arg, act == "ok")
    if act == "menu":
        return menu(chat)
    if act == "mine":
        return mine(chat)
    if act == "acc":
        a = db["accounts"].get(arg)
        if a and a["chat"] == chat:
            send_config(chat, a)
        return
    if act == "plan" and arg in PLANS:
        db["drafts"][str(chat)] = {"days": arg}
        return say(chat, "اختار النوع:", [[(n, "type:" + k)] for k, n in TYPES.items()])
    if act == "renew" and db["accounts"].get(arg, {}).get("chat") == chat:
        db["drafts"][str(chat)] = {"renew": arg}
        return say(chat, "مدة التجديد:",
                   [[("%s يوم · %d درهم" % (d, p[0]), "days:" + d)] for d, p in PLANS.items()])
    if act == "type" and arg in TYPES and "days" in draft and "renew" not in draft:
        draft["type"] = arg
        draft.pop("app", None)
        if arg == "ssh":
            return say(chat, "اختار التطبيق:", [[(n, "app:" + n)] for n in APPS])
        return ask_pay(chat)
    if act == "app" and arg in APPS and draft.get("type") == "ssh":
        draft["app"] = arg
        return ask_pay(chat)
    if act == "days" and arg in PLANS and "renew" in draft:
        draft["days"] = arg
        return ask_pay(chat)
    if act == "pay" and arg in PAY and ready(draft):
        info = cfg["pay"].get(arg)
        if not info:
            return say(chat, "هاد الطريقة ما متوفراش دابا، اختار وحدة أخرى.")
        draft["pay"] = arg
        dh, usd = PLANS[draft["days"]]
        price = "%d$" % usd if arg in USD_PAY else "%d درهم" % dh
        say(chat, "<b>%s</b>\nالثمن: <b>%s</b>\n<code>%s</code>\n\nمن بعد الخلاص صيفط هنا <b>صورة التوصيل</b>."
            % (PAY[arg], price, html.escape(info)))


def receipt(msg):
    chat = msg["chat"]["id"]
    draft = db["drafts"].get(str(chat), {})
    if not ready(draft) or "pay" not in draft:
        return menu(chat)
    if any(o["chat"] == chat and o["state"] in ("pending", "processing") for o in db["orders"].values()):
        return say(chat, "عندك طلب كيتسنى الموافقة، صبر شوية 🙏")

    oid = str(db["seq"] + 1)
    who = msg.get("from", {})
    caption = "🧾 طلب #%s\n%s (@%s)\n%s يوم · %s · %s" % (
        oid, who.get("first_name", ""), who.get("username", "-"),
        draft["days"], PAY[draft["pay"]], label(draft))
    try:
        api("copyMessage", chat_id=cfg["admin"], from_chat_id=chat, message_id=msg["message_id"],
            caption=caption,
            reply_markup={"inline_keyboard": [[{"text": "✅ موافقة", "callback_data": "ok:" + oid},
                                               {"text": "❌ رفض", "callback_data": "no:" + oid}]]})
    except Exception as e:
        print("receipt forward failed:", type(e).__name__, flush=True)
        return say(chat, "ما قدرناش نوصلو التوصيل دابا، صيفطو مرة خرى من فضلك.")

    db["seq"] += 1
    db["orders"][oid] = dict(draft, chat=chat, state="pending")
    db["drafts"].pop(str(chat), None)
    say(chat, "وصلنا التوصيل ✅ غادي يتراجع ويوصلك الكونفيغ.")


# ---------- admin ----------

def admin_panel(chat):
    orders = [(oid, o) for oid, o in db["orders"].items() if o["state"] in ("pending", "processing")]
    live = sum(1 for a in db["accounts"].values() if active(a))
    lines = ["🛠 <b>لوحة الأدمن</b>", "حسابات نشطة: <b>%d</b>" % live, "طلبات معلقة: <b>%d</b>" % len(orders)]
    rows = []
    for oid, o in orders[:20]:
        lines.append("#%s · %s يوم · %s · %s%s" % (
            oid, o["days"], html.escape(label(o)), PAY.get(o.get("pay"), "?"),
            "" if o["state"] == "pending" else " (قيد المعالجة)"))
        if o["state"] == "pending":
            rows.append([("✅ #" + oid, "ok:" + oid), ("❌ #" + oid, "no:" + oid)])
    say(chat, "\n".join(lines), rows or None)


def decide(oid, approved):
    order = db["orders"].get(oid)
    if not order or order["state"] != "pending":
        return say(cfg["admin"], "الطلب #%s سبق وتعالج." % oid)
    chat, days = order["chat"], int(order["days"])

    if not approved:
        order["state"] = "rejected"
        save(DB, db)
        say(chat, "❌ ما تأكدش الخلاص. إلا كان غلط، تواصل مع الدعم.")
        return say(cfg["admin"], "تم رفض الطلب #" + oid)

    order["state"] = "processing"       # saved first: a crash must never create two accounts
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
            a = db["accounts"][key] = {"chat": chat, "type": proto, "name": name, "secret": secret,
                                       "app": order.get("app"), "until": later(None, days)}
    except Exception as e:
        order["state"] = "pending"
        save(DB, db)
        return say(cfg["admin"], "⚠️ الطلب #%s ما دازش: %s\nعاود برك على موافقة من بعد ما تصلح المشكل."
                   % (oid, html.escape(str(e) or type(e).__name__)))

    order["state"], order["account"] = "done", key
    save(DB, db)
    send_config(chat, a)
    say(chat, NOTICE)
    say(cfg["admin"], "✅ الطلب #%s: %s حتى %s" % (oid, html.escape(a["name"]), a["until"]))


def remind():
    for a in db["accounts"].values():
        left = (datetime.date.fromisoformat(a["until"]) - today()).days
        if 0 <= left <= 3 and not a.get("reminded"):
            say(a["chat"], "⏰ الاشتراك <b>%s</b> غادي يسالي فـ %s. صيفط /start وكليك على حساباتي باش تجدد."
                % (html.escape(a["name"]), a["until"]))
            a["reminded"] = True


# ---------- dispatch / runtime ----------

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
    chat = msg["chat"]["id"]
    if "photo" in msg or "document" in msg:
        return receipt(msg)
    text = (msg.get("text") or "").strip()
    if chat == cfg["admin"] and text.startswith("/admin"):
        return admin_panel(chat)
    if text == "حساباتي":
        return mine(chat)
    menu(chat)


def setup():
    if os.geteuid() != 0 or not os.path.exists(CORE):
        sys.exit("Run as root on a server where install.sh is already installed.")
    os.makedirs(DIR, 0o700, exist_ok=True)

    old = load(CFG, {})
    token = getpass.getpass("NEW bot token (not the admin bot): ").strip() or old.get("token", "")
    if not token:
        sys.exit("Bot token is required.")
    chat_id = input("Your Telegram chat ID: ").strip() or str(old.get("admin", ""))
    if not chat_id.lstrip("-").isdigit():
        sys.exit("Chat ID must be a number.")
    pay = old.get("pay", {})
    for key, name in PAY.items():
        value = input("Payment details for %s (empty = keep/skip): " % name).strip()
        if value:
            pay[key] = value
    save(CFG, {"token": token, "admin": int(chat_id), "pay": pay})

    if os.path.exists(TPL):
        print("Keeping existing", TPL)
    else:
        save(TPL, DEFAULT_TEMPLATES)
        print("Created", TPL)

    target = DIR + "/eyad_sales_bot.py"
    if os.path.abspath(__file__) != target:
        with open(__file__, "rb") as src, open(target, "wb") as dst:
            dst.write(src.read())
    with open(UNIT, "w") as f:
        f.write("[Unit]\nDescription=EYAD TECH sales bot\nAfter=network-online.target\n\n[Service]\n"
                "ExecStart=/usr/bin/python3 %s\nRestart=always\nRestartSec=5\n\n"
                "[Install]\nWantedBy=multi-user.target\n" % target)
    for cmd in (["systemctl", "daemon-reload"], ["systemctl", "enable", "eyad-sales"],
                ["systemctl", "restart", "eyad-sales"]):
        subprocess.run(cmd, check=True)
    print("Done. Open your new bot and send /start.")


def run():
    global cfg, db, tpl, core
    cfg, tpl = load(CFG, None), load(TPL, None)
    if not cfg or not tpl:
        sys.exit("Missing %s or %s. Run: python3 %s --install" % (CFG, TPL, os.path.basename(__file__)))

    db = load(DB, None) or {}
    db.setdefault("seq", 0)
    db.setdefault("offset", 0)
    db.setdefault("drafts", {})
    db.setdefault("orders", {})
    db.setdefault("accounts", {})

    spec = importlib.util.spec_from_file_location("core", CORE)
    if spec is None or not os.path.exists(CORE):
        sys.exit("Core not found: " + CORE)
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
