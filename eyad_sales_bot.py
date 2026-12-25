#!/usr/bin/env python3
# EYAD TECH sales bot v2: order -> receipt -> admin decision -> account + config.
# Python 3, standard library only. Data lives in /etc/eyadsales/ (config.json, db.json, templates.json).
import datetime, getpass, html, importlib.util, json, os, re, subprocess, sys, time
import urllib.error, urllib.request

DIR = "/etc/eyadsales"
CFG, DB, TPL = DIR + "/config.json", DIR + "/db.json", DIR + "/templates.json"
CORE = "/usr/local/bin/eyadtech-core.py"
DOMAIN_FILE = "/etc/eyadtech_domain"
UNIT = "/etc/systemd/system/eyad-sales.service"
VERSION = 2

PLANS = {"30": (20, 2), "60": (30, 3), "90": (40, 4)}      # v1 defaults, used by the migration
PAY = {"cash": "كاش بلوس", "cih": "CIH بنك", "brid": "بريد بنك",
       "atw": "التجاري وفا بنك", "bin": "Binance", "pp": "PayPal"}
USD_PAY = ("bin", "pp")
TYPES = {"vless": "V2Ray", "ssh": "SSH"}
APPS = ["HTTP Custom", "Dark Tunnel", "NPV Tunnel", "NetMod"]
FIELDS = {"ws": "السيرفر WS (80)", "payload": "البيلود", "proxy": "البروكسي",
          "ssl": "السيرفر SSL (443)", "sni": "SNI"}
CUR = {"dh": "درهم", "usd": "$"}
OPEN = ("pending", "processing")
REASONS = {"1": "التوصيل غير واضح", "2": "المبلغ ناقص", "3": "توصيل مكرر"}
LINE = "──────────────"

_SSH_APP = {
    "ws": "{host}:80@{user}:{secret}",
    "payload": "GET /cdn-cgi HTTP/1.1 [lf]Host:dev-guest-cf.pscp.tv[lf][lf]ACL / HTTP/1.1 [lf]Host: [host] "
               "[crlf]Connection:[lf]Upgrade: Websocket[lf][lf]",
    "proxy": "guest-cf.pscp.tv:8080",
    "ssl": "{host}:443@{user}:{secret}",
    "sni": "google.com",
}
DEFAULT_TEMPLATES = {
    "vless": "vless://{secret}@104.18.37.127:443?encryption=none&security=tls&sni={host}"
             "&type=ws&host={host}&path=%2Fvless#{user}",
    "ssh": {app: dict(_SSH_APP) for app in APPS},
}

DEFAULT_NOTICE = """◈ إعلان مهم لجميع المشتركين

باش نحافظو على جودة الاتصال ونضمنو الاستقرار والسرعة فجميع السيرفرات، كنخبروكم أنه تم رسمياً تفعيل نظام المراقبة التلقائية للاتصال.

▸ كل حساب (كونفيغ) مخصص لجهاز واحد فقط.

▸ إلا تم استعمال نفس الكونفيغ فكثر من جهاز فنفس الوقت، النظام غادي يوقف الحساب تلقائياً.

▸ المرجو من جميع المشتركين يحتافظو بالكونفيغ ديالهم وما يشاركوه مع حتى واحد، باش يتفاداو توقيف الاشتراك ديالهم.

شكراً على تفهمكم وثقتكم وتعاونكم الدائم."""

DEFAULT_WELCOME = "مرحبا بيك فـ EYAD TECH\nاشتراكات سريعة ومستقرة، اختار من القائمة."

cfg, db, tpl, core = {}, {}, {}, None
EDIT = None     # (chat, message_id) of the menu message being navigated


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


def backup(path):
    """One-time copy of a v1 file before it is migrated."""
    target = path + ".v1.bak"
    if not os.path.exists(path) or os.path.exists(target):
        return
    with open(path, encoding="utf-8") as f:
        save(target, json.load(f))


def money(order_like):
    return "%g %s" % (order_like.get(order_like.get("cur", "dh"), 0), CUR[order_like.get("cur", "dh")])


def add_user(chat, who=None):
    u = db["users"].setdefault(str(chat), {"name": "", "username": "", "blocked": False})
    if who:
        u["name"] = who.get("first_name", "")
        u["username"] = who.get("username", "")
    return u


def snapshot(d):
    """Freeze plan and price on a draft/order so later edits never change it."""
    days = str(d["days"])
    plan = cfg["plans"].get(d.get("plan", days), {})
    old = PLANS.get(days, (0, 0))
    d.setdefault("plan", days)
    d.setdefault("dh", plan.get("dh", old[0]))
    d.setdefault("usd", plan.get("usd", old[1]))
    if "pay" in d:
        d.setdefault("cur", cfg["methods"].get(d["pay"], {}).get("currency",
                     "usd" if d["pay"] in USD_PAY else "dh"))
        d.setdefault("method", method_name(d["pay"]))


def method_name(key):
    return cfg["methods"].get(key, {}).get("name") or PAY.get(key, key or "?")


def migrate():
    """Add the v2 structure without removing or renaming anything that v1 wrote."""
    global db
    new_cfg = cfg.get("version") != VERSION
    new_db = db.get("version") != VERSION
    if new_cfg:
        backup(CFG)
        backup(TPL)
    if new_db:
        backup(DB)

    if "methods" not in cfg:
        cfg["methods"] = {k: {"name": PAY.get(k, k), "currency": "usd" if k in USD_PAY else "dh",
                              "info": v, "active": True} for k, v in cfg.get("pay", {}).items() if v}
    cfg.setdefault("plans", {k: {"days": int(k), "dh": p[0], "usd": p[1], "active": True}
                             for k, p in PLANS.items()})
    for key, value in (("maintenance", False), ("support", ""), ("welcome", DEFAULT_WELCOME),
                       ("notice", DEFAULT_NOTICE), ("next_id", 1)):
        cfg.setdefault(key, value)

    tpl.setdefault("vless", DEFAULT_TEMPLATES["vless"])
    tpl.setdefault("ssh", {})
    tpl.setdefault("ssh_archive", {})
    if new_cfg:                 # only once, so an app removed by the admin stays removed
        for app in APPS:
            tpl["ssh"].setdefault(app, dict(_SSH_APP))

    for key, value in (("seq", 0), ("offset", 0), ("drafts", {}), ("orders", {}),
                       ("accounts", {}), ("users", {}), ("input", {}), ("broadcast", None)):
        db.setdefault(key, value)
    for item in list(db["accounts"].values()) + list(db["orders"].values()):
        add_user(item["chat"])
    for chat in db["drafts"]:
        add_user(chat)
    for o in list(db["orders"].values()) + list(db["drafts"].values()):
        if "days" in o:
            snapshot(o)

    cfg["version"] = db["version"] = VERSION
    save(TPL, tpl)
    save(DB, db)
    save(CFG, cfg)


# ---------- telegram ----------

class TgError(Exception):
    def __init__(self, description, code=0, retry_after=0):
        super().__init__(description)
        self.code, self.retry_after = code, retry_after


def api(method, **params):
    req = urllib.request.Request("https://api.telegram.org/bot%s/%s" % (cfg["token"], method),
                                 json.dumps(params).encode(), {"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=70) as r:
            body = json.load(r)
    except urllib.error.HTTPError as e:
        try:
            body = json.load(e)
        except ValueError:
            raise TgError(method, e.code)
    if not body.get("ok"):
        raise TgError(body.get("description", method), body.get("error_code", 0),
                      body.get("parameters", {}).get("retry_after", 0))
    return body["result"]


def quiet(method, **params):
    try:
        return api(method, **params)
    except Exception as e:
        print(method, "failed:", type(e).__name__, e, flush=True)
        return None


def markup(rows):
    def btn(b):
        if isinstance(b, dict):
            return b
        return {"text": b[0], "callback_data": b[1]}
    return {"inline_keyboard": [[btn(b) for b in r] for r in rows or []]}


def say(chat, text, rows=None):
    p = {"chat_id": chat, "text": text, "parse_mode": "HTML", "disable_web_page_preview": True}
    if rows:
        p["reply_markup"] = markup(rows)
    result = quiet("sendMessage", **p)
    return result.get("message_id", True) if isinstance(result, dict) else result


def show(chat, text, rows=None):
    """Edit the current menu message; send a new one if that is not possible."""
    if EDIT and EDIT[0] == chat:
        try:
            api("editMessageText", chat_id=chat, message_id=EDIT[1], text=text, parse_mode="HTML",
                disable_web_page_preview=True, reply_markup=markup(rows))
            return EDIT[1]
        except Exception as e:
            if "not modified" in str(e):
                return EDIT[1]
    return say(chat, text, rows)


# ---------- helpers ----------

def esc(x):
    return html.escape(str(x))


def today():
    return datetime.date.today()


def stamp():
    return datetime.datetime.now().strftime("%Y-%m-%d %H:%M")


def later(current, days):
    base = max(today(), datetime.date.fromisoformat(current)) if current else today()
    return (base + datetime.timedelta(days=days)).isoformat()


def active(a):
    return a["until"] >= today().isoformat()


def dot(a):
    return "●" if active(a) else "○"


def title(t):
    return "✦ <b>%s</b>\n%s" % (t, LINE)


def quote(lines):
    return "<blockquote>%s</blockquote>" % "\n".join(lines)


HOME = ("⌂ الرئيسية", "menu")


def nav(back=None):
    return [("‹ رجوع", back), HOME] if back else [HOME]


def is_admin(chat):
    return chat == cfg["admin"]


def label(d):
    if "renew" in d:
        return "تجديد " + d["renew"]
    if d.get("type") == "ssh":
        return "SSH · " + d.get("app", "")
    return TYPES.get(d.get("type"), "?")


def ready(d):
    if "days" not in d:
        return False
    if "renew" in d or d.get("type") == "vless":
        return True
    return d.get("type") == "ssh" and "app" in d


def open_order(chat):
    return next((oid for oid, o in db["orders"].items() if o["chat"] == chat and o["state"] in OPEN), None)


def owned(chat, key):
    a = db["accounts"].get(key)
    return a if a and a["chat"] == chat else None


def plans_on():
    return sorted(((k, p) for k, p in cfg["plans"].items() if p["active"]), key=lambda x: x[1]["days"])


def methods_on():
    return [(k, m) for k, m in cfg["methods"].items() if m["active"] and m["info"]]


def host():
    try:
        with open(DOMAIN_FILE, encoding="utf-8") as f:
            value = f.read().strip()
    except FileNotFoundError:
        value = ""
    if not value:
        raise RuntimeError("ملف الدومين %s خاوي" % DOMAIN_FILE)
    return value


# ---------- config delivery ----------

def fill(text, a, h):
    return (text.replace("{host}", h).replace("{user}", a["name"])
            .replace("{secret}", a["secret"]).replace("{until}", a["until"]))


def send_config(chat, a, head=""):
    try:
        h, rows = host(), []
        head = head or title("الكونفيغ ديالك")
        if a["type"] == "vless":
            link = fill(tpl["vless"], a, h)
            body = "<code>%s</code>" % esc(link)
            if len(link) <= 256:
                rows.append([{"text": "◇ نسخ الكونفيغ", "copy_text": {"text": link}}])
        else:
            app = a.get("app") or APPS[0]
            t = tpl["ssh"].get(app) or tpl["ssh_archive"][app]
            body = "\n\n".join("▸ <b>%s</b>\n<code>%s</code>" % (n, esc(fill(t[f], a, h)))
                               for f, n in FIELDS.items() if t.get(f))
            head += "\n◈ " + esc(app)
        rows.append([("↻ تجديد", "renew:" + a["type"] + ":" + a["name"]), HOME])
        text = "%s\n%s <code>%s</code> · صالح حتى <code>%s</code>\n\n%s" % (
            head, dot(a), esc(a["name"]), a["until"], body)
        if not say(chat, text, rows):
            raise RuntimeError("تيليغرام ما قبلش الرسالة")
        return True
    except Exception as e:
        print("config failed:", type(e).__name__, e, flush=True)
        say(cfg["admin"], "✕ ما قدرتش نصيفط كونفيغ <code>%s</code>: %s" % (esc(a["name"]), esc(e)))
        return False


# ---------- customer flow ----------

def menu(chat):
    show(chat, "%s\n%s" % (title("EYAD TECH"), esc(cfg["welcome"])),
         [[("✦ شراء اشتراك", "buy")], [("◈ حساباتي", "mine"), ("◇ طلباتي", "orders")],
          [("▸ الدعم الفني", "support")]])


def support(chat):
    s = cfg["support"].strip()
    url = "https://t.me/" + s[1:] if s.startswith("@") else s if s.startswith("https://") else ""
    rows = [[{"text": "▸ تواصل مع الدعم", "url": url}]] if url else []
    show(chat, "%s\n%s" % (title("الدعم الفني"), "<code>%s</code>" % esc(s) if s else "ما تحددش دابا."),
         rows + [nav()])


def buy(chat):
    rows = [[("▸ %d يوم · %g درهم / %g$" % (p["days"], p["dh"], p["usd"]), "plan:" + k)] for k, p in plans_on()]
    show(chat, title("اختار العرض") if rows else title("ما كاين حتى عرض دابا"), rows + [nav("menu")])


def mine(chat):
    accs = sorted(((k, a) for k, a in db["accounts"].items() if a["chat"] == chat),
                  key=lambda x: (not active(x[1]), x[1]["until"]))
    rows = [[("%s %s · %s" % (dot(a), a["name"], a["until"]), "acc:" + k), ("↻ تجديد", "renew:" + k)]
            for k, a in accs]
    show(chat, title("حساباتي") + ("\n● نشط   ○ منتهي" if rows else "\nما عندك حتى حساب دابا."),
         rows + [nav("menu")])


def status(o):
    return {"done": "✓ مكتمل", "rejected": "✕ مرفوض"}.get(o["state"], "◷ جاري معالجة الطلب")


def card(oid, o):
    lines = ["<b>الطلب</b> <code>#%s</code>" % oid, "<b>الحالة:</b> " + status(o), LINE,
             "▸ العرض: %s يوم" % o["days"], "▸ النوع: " + esc(label(o)),
             "▸ الدفع: " + esc(o.get("method") or method_name(o.get("pay"))),
             "▸ الثمن: <code>%s</code>" % money(o), "▸ التاريخ: " + o.get("created", "—")]
    if o.get("reason"):
        lines.append("▸ السبب: " + esc(o["reason"]))
    return quote(lines)


def my_orders(chat):
    ids = sorted((k for k, o in db["orders"].items() if o["chat"] == chat), key=int, reverse=True)[:10]
    rows = [[("%s #%s · %s يوم" % (status(db["orders"][i])[0], i, db["orders"][i]["days"]), "ord:" + i)]
            for i in ids]
    show(chat, title("طلباتي") + ("\n◷ معالجة   ✓ مكتمل   ✕ مرفوض" if ids else "\nما عندك حتى طلب."),
         rows + [nav("menu")])


def ask_pay(chat, d):
    back = "renew:" + d["renew"] if "renew" in d else "plan:" + d["plan"]
    lines = ["<b>ملخص الطلب</b>", LINE, "▸ العرض: %s يوم" % d["days"], "▸ النوع: " + esc(label(d)),
             "▸ الثمن: <code>%g درهم</code> / <code>%g$</code>" % (d["dh"], d["usd"])]
    rows = [[("◇ %s (%s)" % (m["name"], CUR[m["currency"]]), "pay:" + k)] for k, m in methods_on()]
    show(chat, quote(lines) + ("\nاختار طريقة الدفع:" if rows else "\nما كاينة حتى طريقة دفع دابا."),
         rows + [nav(back)])


def set_days(d, pid):
    p = cfg["plans"][pid]
    for k in ("dh", "usd", "pay", "cur", "method"):
        d.pop(k, None)
    d.update(plan=pid, days=str(p["days"]), dh=p["dh"], usd=p["usd"])


def customer_button(chat, act, arg):
    drafts, key = db["drafts"], str(chat)
    d = drafts.get(key, {})
    plan_ok = cfg["plans"].get(d.get("plan"), {}).get("active")

    if act == "menu":
        return menu(chat)
    if act == "support":
        return support(chat)
    if act == "buy":
        return buy(chat)
    if act == "mine":
        return mine(chat)
    if act == "orders":
        return my_orders(chat)
    if act == "ord":
        o = db["orders"].get(arg)
        if o and o["chat"] == chat:
            return show(chat, card(arg, o), [nav("orders")])
    if act == "acc":
        a = owned(chat, arg)
        if a:
            return send_config(chat, a)
    if act == "plan" and cfg["plans"].get(arg, {}).get("active"):
        d = drafts[key] = {}
        set_days(d, arg)
        return show(chat, title("اختار النوع"),
                    [[("▸ " + n, "type:" + k)] for k, n in TYPES.items()] + [nav("buy")])
    if act == "type" and arg in TYPES and plan_ok and "renew" not in d:
        d["type"] = arg
        d.pop("app", None)
        if arg == "ssh":
            return show(chat, title("اختار التطبيق"),
                        [[("▸ " + n, "app:" + n)] for n in tpl["ssh"]] + [nav("plan:" + d["plan"])])
        return ask_pay(chat, d)
    if act == "app" and arg in tpl["ssh"] and d.get("type") == "ssh" and plan_ok:
        d["app"] = arg
        return ask_pay(chat, d)
    if act == "renew" and owned(chat, arg):
        drafts[key] = {"renew": arg}
        rows = [[("▸ %d يوم · %g درهم / %g$" % (p["days"], p["dh"], p["usd"]), "days:" + k)]
                for k, p in plans_on()]
        return show(chat, title("مدة التجديد"), rows + [nav("mine")])
    if act == "days" and cfg["plans"].get(arg, {}).get("active") and "renew" in d:
        set_days(d, arg)
        return ask_pay(chat, d)
    if act == "pay" and ready(d) and plan_ok:
        m = dict(methods_on()).get(arg)
        if m:
            d.update(pay=arg, cur=m["currency"], method=m["name"])
            text = "%s\n▸ المبلغ: <code>%s</code>\n\n<code>%s</code>\n\n%s\nمن بعد الخلاص صيفط هنا <b>صورة التوصيل</b>." % (
                title(esc(m["name"])), money(d), esc(m["info"]), LINE)
            return show(chat, text, [nav("back_pay")])
    if act == "back_pay" and ready(d):
        return ask_pay(chat, d)
    return show(chat, "◇ هاد الاختيار ما بقاش متوفر، بدا من جديد.", [nav()])


def receipt(msg):
    chat = msg["chat"]["id"]
    d = db["drafts"].get(str(chat), {})
    if not ready(d) or "pay" not in d:
        return menu(chat)
    if open_order(chat):
        return say(chat, "◷ عندك طلب كيتسنى الموافقة، صبر شوية.", [[("◇ طلباتي", "orders")]])

    oid = str(db["seq"] + 1)
    photo = msg["photo"][-1] if "photo" in msg else msg["document"]
    uid = photo.get("file_unique_id")
    dup = next((i for i, o in db["orders"].items() if uid and o.get("receipt") == uid), None)
    order = dict(d, chat=chat, state="pending", created=stamp(), receipt=uid)
    u = add_user(chat)
    caption = "◈ طلب <code>#%s</code>\n%s (@%s) · <code>%s</code>\n%s يوم · %s\n%s · <code>%s</code>" % (
        oid, esc(u["name"][:60]), esc(u["username"] or "-"), chat, d["days"], esc(label(d)),
        esc(d["method"]), money(d))
    if dup:
        caption += "\n✕ تنبيه: نفس الملف تصيفط فالطلب #" + dup
    try:
        api("copyMessage", chat_id=cfg["admin"], from_chat_id=chat, message_id=msg["message_id"],
            caption=caption, parse_mode="HTML",
            reply_markup=markup([[("✓ موافقة", "ok:" + oid), ("✕ رفض", "no:" + oid)]]))
    except Exception as e:
        print("receipt forward failed:", type(e).__name__, flush=True)
        return say(chat, "✕ ما قدرناش نوصلو التوصيل دابا، صيفطو مرة أخرى من فضلك.")

    db["seq"] += 1
    db["orders"][oid] = order
    db["drafts"].pop(str(chat), None)
    save(DB, db)
    order["card"] = say(chat, card(oid, order), [[("◇ طلباتي", "orders"), HOME]])


# ---------- orders (admin decisions) ----------

def update_card(oid, o):
    if isinstance(o.get("card"), int):
        quiet("editMessageText", chat_id=o["chat"], message_id=o["card"], text=card(oid, o),
              parse_mode="HTML", reply_markup=markup([[("◇ طلباتي", "orders"), HOME]]))


def reject(oid, reason):
    o = db["orders"].get(oid)
    if not o or o["state"] != "pending":
        return say(cfg["admin"], "◇ الطلب #%s سبق وتعالج." % esc(oid))
    o.update(state="rejected", reason=reason, done_at=stamp())
    save(DB, db)
    update_card(oid, o)
    say(o["chat"], "✕ <b>الطلب ما تقبلش</b>\n%s\nإلا كان غلط، تواصل مع الدعم." % card(oid, o),
        [[("▸ الدعم الفني", "support"), HOME]])
    say(cfg["admin"], "✕ تم رفض الطلب <code>#%s</code>" % oid, [[("‹ الطلبات", "a_orders")]])


def approve(oid):
    order = db["orders"].get(oid)
    if not order or order["state"] != "pending":
        return say(cfg["admin"], "◇ الطلب #%s سبق وتعالج." % esc(oid))
    chat, days = order["chat"], int(order["days"])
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
    except (Exception, SystemExit) as e:
        order["state"] = "pending"
        save(DB, db)
        return say(cfg["admin"], "✕ الطلب #%s ما دازش: %s\nعاود وافق من بعد ما تصلح المشكل."
                   % (oid, esc(str(e) or type(e).__name__)),
                   [[("✓ عاود", "ok:" + oid), ("✕ رفض", "no:" + oid)]])

    order.update(state="done", account=key, done_at=stamp())
    save(DB, db)
    update_card(oid, order)
    sent = send_config(chat, a, "✓ <b>الطلب</b> <code>#%s</code> <b>مكتمل</b>\n%s" % (oid, LINE))
    say(chat, quote([esc(cfg["notice"])]))
    say(cfg["admin"], "✓ الطلب <code>#%s</code>: <code>%s</code> حتى %s%s" % (
        oid, esc(a["name"]), a["until"], "" if sent else "\n✕ الكونفيغ ما وصلش، عاود صيفطو من بطاقة الحساب."))


# ---------- admin panel ----------

def admin_home(chat):
    show(chat, title("لوحة الأدمن") + ("\n◷ وضع الصيانة مفعل" if cfg["maintenance"] else ""),
         [[("◈ الإحصائيات", "a_stats"), ("◈ الطلبات", "a_orders")],
          [("◈ طرق الدفع", "a_methods"), ("◈ العروض", "a_plans")],
          [("◈ التطبيقات والقوالب", "a_tpl")], [("◈ الحسابات والزبناء", "a_search")],
          [("◈ إعلان جماعي", "a_bc"), ("◈ الإعدادات", "a_set")], [HOME]])


BACK = [("‹ رجوع", "a_home"), HOME]


def stats(chat):
    done = [o for o in db["orders"].values() if o["state"] == "done"]
    lines = []
    for name, prefix in (("اليوم", today().isoformat()), ("هاد الشهر", today().isoformat()[:7]), ("الإجمالي", "")):
        sel = [o for o in done if o.get("done_at", "").startswith(prefix)]
        sums = {c: sum(o.get(c, 0) for o in sel if o.get("cur", "dh") == c) for c in CUR}
        lines.append("▸ %s: <code>%g درهم</code> + <code>%g$</code> (%d طلب)" % (name, sums["dh"], sums["usd"], len(sel)))
    old = sum(1 for o in done if "done_at" not in o)
    if old:
        lines.append("◇ %d طلب من النسخة القديمة بلا تاريخ: محسوبين غير فالإجمالي." % old)
    info = ["▸ المستخدمين: <code>%d</code>" % len(db["users"]),
            "● الحسابات النشطة: <code>%d</code>" % sum(map(active, db["accounts"].values())),
            "◷ الطلبات المعلقة: <code>%d</code>" % sum(o["state"] in OPEN for o in db["orders"].values())]
    show(chat, "%s\n%s\n%s" % (title("الإحصائيات"), quote(lines), quote(info)), [[("↻ تجديد", "a_stats")], BACK])


def admin_orders(chat):
    ids = sorted((k for k, o in db["orders"].items() if o["state"] in OPEN), key=int)
    rows = [[("◷ #%s · %s يوم · %s" % (i, db["orders"][i]["days"], money(db["orders"][i])), "a_ord:" + i)]
            for i in ids[:20]]
    show(chat, title("الطلبات المعلقة: %d" % len(ids)), rows + [[("↻ تجديد", "a_orders")], BACK])


def admin_order(chat, oid):
    o = db["orders"].get(oid)
    if not o:
        return admin_orders(chat)
    rows = []
    if o["state"] == "pending":
        rows.append([("✓ موافقة", "ok:" + oid), ("✕ رفض", "no:" + oid)])
    if o["state"] == "processing":
        rows.append([("↻ رجعو معلق (تأكد من السيرفر أولاً)", "a_unstick:" + oid)])
    rows.append([("◇ الزبون", "a_user:%s" % o["chat"])])
    show(chat, card(oid, o), rows + [[("‹ رجوع", "a_orders"), HOME]])


def reason_menu(chat, oid):
    rows = [[("✕ " + r, "why:%s:%s" % (oid, k))] for k, r in REASONS.items()]
    rows += [[("◇ سبب مخصص", "why:%s:c" % oid)], [("‹ رجوع", "a_ord:" + oid)]]
    # a new message: the receipt photo above stays visible
    say(chat, "سبب رفض الطلب <code>#%s</code>:" % esc(oid), rows)


def ask(chat, kind, text, back, **extra):
    db["input"] = dict(extra, kind=kind, back=back)
    show(chat, "◇ %s\n\n<code>/cancel</code> للإلغاء" % text, [[("✕ إلغاء", back)]])


def methods(chat):
    rows = [[("%s %s (%s)" % ("●" if m["active"] else "○", m["name"], CUR[m["currency"]]), "a_m:" + k)]
            for k, m in cfg["methods"].items()]
    show(chat, title("طرق الدفع"), rows + [[("✦ إضافة طريقة", "a_madd")], BACK])


def method_view(chat, k):
    m = cfg["methods"].get(k)
    if not m:
        return methods(chat)
    lines = ["<b>%s</b>" % esc(m["name"]), "▸ العملة: " + CUR[m["currency"]],
             "▸ " + ("● مفعلة" if m["active"] else "○ معطلة"), "<code>%s</code>" % esc(m["info"])]
    show(chat, quote(lines), [
        [("▸ الاسم", "a_medit:name:" + k), ("▸ المعلومات", "a_medit:info:" + k)],
        [("▸ تبديل العملة", "a_mcur:" + k), ("○ تعطيل" if m["active"] else "● تفعيل", "a_mtog:" + k)],
        [("✕ حذف", "a_del:m:" + k)], [("‹ رجوع", "a_methods"), HOME]])


def plans_view(chat):
    rows = [[("%s %d يوم · %g درهم / %g$" % ("●" if p["active"] else "○", p["days"], p["dh"], p["usd"]), "a_p:" + k)]
            for k, p in sorted(cfg["plans"].items(), key=lambda x: x[1]["days"])]
    show(chat, title("العروض والأسعار"), rows + [[("✦ إضافة عرض", "a_padd")], BACK])


def plan_view(chat, k):
    p = cfg["plans"].get(k)
    if not p:
        return plans_view(chat)
    lines = ["▸ المدة: %d يوم" % p["days"], "▸ الدرهم: %g" % p["dh"], "▸ الدولار: %g" % p["usd"],
             "● مفعل" if p["active"] else "○ معطل"]
    show(chat, quote(lines), [
        [("▸ الأيام", "a_pedit:days:" + k), ("▸ الدرهم", "a_pedit:dh:" + k), ("▸ الدولار", "a_pedit:usd:" + k)],
        [("○ تعطيل" if p["active"] else "● تفعيل", "a_ptog:" + k), ("✕ حذف", "a_del:p:" + k)],
        [("‹ رجوع", "a_plans"), HOME]])


def templates_view(chat):
    rows = [[("▸ " + app, "a_app:" + app)] for app in tpl["ssh"]]
    show(chat, title("التطبيقات والقوالب"),
         rows + [[("✦ إضافة تطبيق", "a_appadd")], [("▸ قالب VLESS", "a_vless")], BACK])


def app_view(chat, app):
    t = tpl["ssh"].get(app)
    if t is None:
        return templates_view(chat)
    body = "\n".join("▸ <b>%s</b>\n<code>%s</code>" % (n, esc(t.get(f, "")[:600])) for f, n in FIELDS.items())
    rows = [[("▸ WS", "a_tf:%s:ws" % app), ("▸ SSL", "a_tf:%s:ssl" % app), ("▸ SNI", "a_tf:%s:sni" % app)],
            [("▸ Payload", "a_tf:%s:payload" % app), ("▸ Proxy", "a_tf:%s:proxy" % app)],
            [("✕ حذف التطبيق", "a_del:a:" + app)], [("‹ رجوع", "a_tpl"), HOME]]
    show(chat, "%s\n%s" % (title(esc(app)), body), rows)


def vless_view(chat):
    show(chat, "%s\n<code>%s</code>" % (title("قالب VLESS"), esc(tpl["vless"])),
         [[("▸ تبديل IP", "a_vip"), ("▸ تبديل القالب", "a_vtpl")], [("‹ رجوع", "a_tpl"), HOME]])


def search_menu(chat):
    ask(chat, "search", "كتب اسم الحساب أو اسم الزبون أو ID ديالو.", "a_home")


def search(chat, q):
    q = q.lower().lstrip("@")
    accs = [(k, a) for k, a in db["accounts"].items() if q in a["name"].lower() or q == str(a["chat"])]
    users = [(i, u) for i, u in db["users"].items()
             if q == i or q in u["name"].lower() or q in u["username"].lower()]
    rows = [[("%s %s · %s" % (dot(a), a["name"], a["until"]), "a_acc:" + k)] for k, a in accs[:15]]
    rows += [[("◇ %s · %s" % (u["name"] or u["username"] or "زبون", i), "a_user:" + i)] for i, u in users[:10]]
    show(chat, title("النتائج: %d" % (len(accs) + len(users))), rows + [[("↻ بحث جديد", "a_search")], BACK])


def user_view(chat, uid):
    u = db["users"].get(uid)
    if not u:
        return admin_home(chat)
    lines = ["<b>%s</b> @%s" % (esc(u["name"] or "—"), esc(u["username"] or "-")),
             "▸ ID: <code>%s</code>" % uid, "▸ " + ("✕ محظور" if u["blocked"] else "● عادي")]
    rows = [[("%s %s · %s" % (dot(a), a["name"], a["until"]), "a_acc:" + k)]
            for k, a in db["accounts"].items() if str(a["chat"]) == uid]
    if uid != str(cfg["admin"]):
        rows.append([("✓ فك الحظر" if u["blocked"] else "✕ حظر", "a_block:%s:%d" % (uid, not u["blocked"]))])
    show(chat, quote(lines), rows + [BACK])


def account_view(chat, key):
    a = db["accounts"].get(key)
    if not a:
        return admin_home(chat)
    lines = ["%s <code>%s</code>" % (dot(a), esc(a["name"])), "▸ النوع: " + esc(label(a)),
             "▸ صالح حتى: <code>%s</code>" % a["until"], "▸ الزبون: <code>%s</code>" % a["chat"]]
    show(chat, quote(lines), [[("↻ تجديد يدوي", "a_ren:" + key)], [("▸ إعادة إرسال الكونفيغ", "a_send:" + key)],
                              [("◇ الزبون", "a_user:%s" % a["chat"])], BACK])


def manual_renew(chat, arg):
    days, until, key = arg.split(":", 2)
    a = db["accounts"].get(key)
    if not a or a["until"] != until:        # stale or double-tapped button
        return show(chat, "◇ هاد التأكيد قديم، ما تبدل والو.", [BACK])
    try:
        core.renew(a["type"], a["name"], int(days))
    except (Exception, SystemExit) as e:
        return show(chat, "✕ التجديد ما دازش: " + esc(e), [[("‹ رجوع", "a_acc:" + key)]])
    a["until"] = later(a["until"], int(days))
    a.pop("reminded", None)
    save(DB, db)
    say(a["chat"], quote(["✓ تجدد الاشتراك <code>%s</code>" % esc(a["name"]), "▸ صالح حتى " + a["until"]]))
    account_view(chat, key)


def settings(chat):
    lines = ["▸ الصيانة: " + ("● مفعلة" if cfg["maintenance"] else "○ متوقفة"),
             "▸ الدعم: <code>%s</code>" % esc(cfg["support"] or "—"),
             "▸ الترحيب:\n" + esc(cfg["welcome"]), LINE, "▸ الإعلان:\n" + esc(cfg["notice"])]
    show(chat, "%s\n%s" % (title("إعدادات المتجر"), quote(lines)),
         [[("○ إيقاف الصيانة" if cfg["maintenance"] else "● تفعيل الصيانة", "a_maint")],
          [("▸ الدعم", "a_sedit:support"), ("▸ الترحيب", "a_sedit:welcome"), ("▸ الإعلان", "a_sedit:notice")], BACK])


def delete_item(kind, k):
    if kind == "m":
        cfg["methods"].pop(k, None)
    elif kind == "p":
        cfg["plans"].pop(k, None)
    elif kind == "a" and k in tpl["ssh"]:
        tpl["ssh_archive"][k] = tpl["ssh"].pop(k)       # existing accounts keep their config
        save(TPL, tpl)
    save(CFG, cfg)


def admin_button(chat, act, arg):
    simple = {"a_home": admin_home, "a_stats": stats, "a_orders": admin_orders, "a_methods": methods,
              "a_plans": plans_view, "a_tpl": templates_view, "a_vless": vless_view,
              "a_search": search_menu, "a_set": settings}
    if act in simple:
        return simple[act](chat)
    if act == "ok":
        if EDIT:
            quiet("editMessageReplyMarkup", chat_id=chat, message_id=EDIT[1], reply_markup=markup([]))
        return approve(arg)
    if act == "no":
        return reason_menu(chat, arg)
    if act == "why":
        oid, _, k = arg.partition(":")
        if k == "c":
            return ask(chat, "reason", "كتب سبب الرفض.", "a_ord:" + oid, id=oid)
        if k in REASONS:
            return reject(oid, REASONS[k])
    if act == "a_ord":
        return admin_order(chat, arg)
    if act == "a_unstick" and db["orders"].get(arg, {}).get("state") == "processing":
        db["orders"][arg]["state"] = "pending"
        return admin_order(chat, arg)
    if act == "a_m":
        return method_view(chat, arg)
    if act == "a_madd":
        return ask(chat, "m_name", "سمية طريقة الدفع الجديدة:", "a_methods")
    if act == "a_medit":
        f, _, k = arg.partition(":")
        return ask(chat, "m_edit", "كتب القيمة الجديدة:", "a_m:" + k, id=k, field=f)
    if act == "a_mc":
        new = db["input"]
        if new.get("kind") == "m_cur" and arg in CUR:
            return ask(chat, "m_info", "معلومات الدفع (RIB، عنوان المحفظة...):", "a_methods",
                       name=new["name"], currency=arg)
        return methods(chat)
    if act in ("a_mcur", "a_mtog") and arg in cfg["methods"]:
        m = cfg["methods"][arg]
        if act == "a_mcur":
            m["currency"] = "usd" if m["currency"] == "dh" else "dh"
        else:
            m["active"] = not m["active"]
        save(CFG, cfg)
        return method_view(chat, arg)
    if act == "a_p":
        return plan_view(chat, arg)
    if act == "a_padd":
        return ask(chat, "p_days", "عدد الأيام:", "a_plans")
    if act == "a_pedit":
        f, _, k = arg.partition(":")
        return ask(chat, "p_edit", "كتب الرقم الجديد:", "a_p:" + k, id=k, field=f)
    if act == "a_ptog" and arg in cfg["plans"]:
        cfg["plans"][arg]["active"] = not cfg["plans"][arg]["active"]
        save(CFG, cfg)
        return plan_view(chat, arg)
    if act == "a_del":
        return show(chat, "✕ متأكد من الحذف؟", [[("✓ نعم، حذف", "a_delok:" + arg), ("‹ لا", "a_home")]])
    if act == "a_delok":
        kind, _, k = arg.partition(":")
        delete_item(kind, k)
        return {"m": methods, "p": plans_view, "a": templates_view}[kind](chat)
    if act == "a_app":
        return app_view(chat, arg)
    if act == "a_appadd":
        return ask(chat, "app_name", "سمية التطبيق (كيبدا بقالب افتراضي):", "a_tpl")
    if act == "a_tf":
        app, _, f = arg.rpartition(":")
        if app in tpl["ssh"] and f in FIELDS:
            return ask(chat, "tf", "القيمة الجديدة لـ %s. المتغيرات: <code>{host} {user} {secret} {until}</code>"
                       % FIELDS[f], "a_app:" + app, id=app, field=f)
    if act == "a_vip":
        return ask(chat, "vip", "كتب IP أو الدومين الجديد:", "a_vless")
    if act == "a_vtpl":
        return ask(chat, "vtpl", "صيفط قالب vless:// الكامل (فيه <code>{secret}</code>):", "a_vless")
    if act == "a_user":
        return user_view(chat, arg)
    if act == "a_block":
        uid, _, flag = arg.partition(":")
        if uid in db["users"] and uid != str(cfg["admin"]):
            db["users"][uid]["blocked"] = flag == "1"
        return user_view(chat, uid)
    if act == "a_acc":
        return account_view(chat, arg)
    if act == "a_send" and arg in db["accounts"]:
        a = db["accounts"][arg]
        ok = send_config(a["chat"], a)
        return show(chat, "✓ تصيفط الكونفيغ." if ok else "✕ ما تصيفطش.", [[("‹ رجوع", "a_acc:" + arg)]])
    if act == "a_ren" and arg in db["accounts"]:
        until = db["accounts"][arg]["until"]
        rows = [[("↻ تأكيد %d يوم" % p["days"], "a_rn:%d:%s:%s" % (p["days"], until, arg))] for _, p in plans_on()]
        return show(chat, title("تجديد يدوي (ما كيتحسبش فالمبيعات)"), rows + [[("‹ رجوع", "a_acc:" + arg)]])
    if act == "a_rn":
        return manual_renew(chat, arg)
    if act == "a_maint":
        cfg["maintenance"] = not cfg["maintenance"]
        save(CFG, cfg)
        return settings(chat)
    if act == "a_sedit" and arg in ("support", "welcome", "notice"):
        return ask(chat, "set", "صيفط النص الجديد:", "a_set", field=arg)
    if act == "a_bc":
        if db["broadcast"]:
            return show(chat, "◷ كاين إعلان كيتصيفط دابا.", [BACK])
        return ask(chat, "bc", "صيفط الرسالة (نص أو صورة أو فيديو).", "a_home")
    if act == "a_bcok" and db["input"].get("kind") == "bc_ok" and not db["broadcast"]:
        targets = [int(i) for i, u in db["users"].items() if not u["blocked"] and int(i) != cfg["admin"]]
        db["broadcast"] = {"msg": db["input"]["msg"], "todo": targets, "ok": 0, "fail": 0}
        db["input"] = {}
        return show(chat, "◷ بدا الإرسال لـ %d مستخدم. غادي يوصلك التقرير." % len(targets), [BACK])
    return admin_home(chat)


def number(text, whole=False):
    text = text.replace(",", ".")
    value = int(text) if whole else float(text)
    if not 0 < value < 1000000:
        raise ValueError
    return int(value) if value == int(value) else value


def admin_input(msg):
    """Handle the value the admin was asked to type. Invalid input keeps the question open."""
    chat, st, text = msg["chat"]["id"], db["input"], (msg.get("text") or "").strip()
    kind, back = st["kind"], st["back"]

    def done(action):
        db["input"] = {}
        act, _, arg = action.partition(":")
        admin_button(chat, act, arg)

    def bad(why):
        say(chat, "✕ " + why, [[("✕ إلغاء", back)]])

    if kind == "bc":
        st.update(kind="bc_ok", msg=msg["message_id"])
        return say(chat, "◇ نصيفط هاد الرسالة للجميع؟", [[("✓ إرسال", "a_bcok"), ("✕ إلغاء", "a_home")]])
    if not text:
        return bad("خاصك تكتب نص.")

    if kind == "search":
        db["input"] = {}
        return search(chat, text)
    if kind == "reason":
        db["input"] = {}
        return reject(st["id"], text[:300])
    if kind == "m_name":
        db["input"] = {"kind": "m_cur", "back": back, "name": text[:40]}
        return say(chat, "العملة:", [[("درهم", "a_mc:dh"), ("$ USD", "a_mc:usd")]])
    if kind == "m_info":
        k, cfg["next_id"] = "m%d" % cfg["next_id"], cfg["next_id"] + 1
        cfg["methods"][k] = {"name": st["name"], "currency": st["currency"], "info": text[:600], "active": True}
        save(CFG, cfg)
        return done("a_m:" + k)
    if kind == "m_edit":
        if st["id"] in cfg["methods"]:
            cfg["methods"][st["id"]][st["field"]] = text[:40 if st["field"] == "name" else 600]
            save(CFG, cfg)
        return done(back)
    if kind in ("p_days", "p_dh", "p_usd", "p_edit"):
        field = st.get("field") or kind[2:]
        try:
            value = number(text, whole=field == "days")
        except ValueError:
            return bad("رقم غير صالح.")
        if kind == "p_days":
            st.update(kind="p_dh", days=value)
            return say(chat, "الثمن بالدرهم:")
        if kind == "p_dh":
            st.update(kind="p_usd", dh=value)
            return say(chat, "الثمن بالدولار:")
        if kind == "p_usd":
            k = str(st["days"])
            if k in cfg["plans"]:
                k, cfg["next_id"] = "p%d" % cfg["next_id"], cfg["next_id"] + 1
            cfg["plans"][k] = {"days": st["days"], "dh": st["dh"], "usd": value, "active": True}
            save(CFG, cfg)
            return done("a_p:" + k)
        if st["id"] in cfg["plans"]:
            cfg["plans"][st["id"]][field] = value
            save(CFG, cfg)
        return done(back)
    if kind == "set":
        if len(text) > (1500 if st["field"] == "notice" else 600):
            return bad("النص طويل بزاف.")
        cfg[st["field"]] = text
        save(CFG, cfg)
        return done(back)
    if kind == "app_name":
        if ":" in text or len(text.encode()) > 40 or text in tpl["ssh"]:
            return bad("سمية غير صالحة: بلا «:»، قصيرة، وماشي مكررة.")
        tpl["ssh"][text] = tpl["ssh_archive"].pop(text, None) or dict(_SSH_APP)
        save(TPL, tpl)
        return done("a_app:" + text)

    if len(text) > 900:
        return bad("القيمة طويلة بزاف (900 حرف كحد أقصى).")
    if kind == "tf" and st["id"] in tpl["ssh"]:
        tpl["ssh"][st["id"]][st["field"]] = text
    elif kind == "vtpl":
        if not text.startswith("vless://") or "{secret}" not in text:
            return bad("القالب خاصو يبدا بـ vless:// ويكون فيه {secret}.")
        tpl["vless"] = text
    elif kind == "vip":
        if not re.fullmatch(r"[A-Za-z0-9.\-]+|\[[0-9a-fA-F:]+\]|\{host\}", text):
            return bad("IP أو دومين غير صالح.")
        new, n = re.subn(r"(?<=@)(\[[^\]]*\]|[^:/?#\[]+)(?=:)", lambda m: text, tpl["vless"], count=1)
        if not n:
            return bad("ما لقيتش العنوان فالقالب، بدل القالب كامل.")
        tpl["vless"] = new
    save(TPL, tpl)
    done(back)


# ---------- background jobs ----------

def broadcast_step(size=20):
    b = db["broadcast"]
    if not b:
        return
    batch, b["todo"] = b["todo"][:size], b["todo"][size:]
    save(DB, db)        # saved first: a restart never sends the same message twice
    for chat in batch:
        for attempt in (1, 2):
            try:
                api("copyMessage", chat_id=chat, from_chat_id=cfg["admin"], message_id=b["msg"])
                b["ok"] += 1
                break
            except Exception as e:
                wait = getattr(e, "retry_after", 0)
                if wait and attempt == 1:
                    time.sleep(wait)
                    continue
                b["fail"] += 1
                break
        time.sleep(0.05)
    if not b["todo"]:
        say(cfg["admin"], quote(["<b>تقرير الإعلان</b>", "✓ نجح: <code>%d</code>" % b["ok"],
                                 "✕ فشل: <code>%d</code>" % b["fail"]]))
        db["broadcast"] = None
    save(DB, db)


def remind():
    for key, a in db["accounts"].items():       # expired accounts are never deleted
        left = (datetime.date.fromisoformat(a["until"]) - today()).days
        if 0 <= left <= 3 and not a.get("reminded"):
            say(a["chat"], quote(["◷ الاشتراك <code>%s</code> غادي يسالي فـ %s." % (esc(a["name"]), a["until"])]),
                [[("↻ تجديد", "renew:" + key), HOME]])
            a["reminded"] = True


# ---------- dispatch / runtime ----------

def handle(u):
    global EDIT
    EDIT = None
    q = u.get("callback_query")
    if q:
        msg = q.get("message", {})
        quiet("answerCallbackQuery", callback_query_id=q["id"])
        if msg.get("chat", {}).get("type", "private") != "private":
            return
        chat, who = q["from"]["id"], q["from"]
    else:
        msg = u.get("message", {})
        if msg.get("chat", {}).get("type") != "private":
            return
        chat, who = msg["chat"]["id"], msg.get("from", {})

    user = add_user(chat, who)
    text = (msg.get("text") or "").strip()
    is_file = not q and ("photo" in msg or "document" in msg)
    act, _, arg = (q.get("data", "") if q else "").partition(":")

    if not is_admin(chat):
        if user["blocked"]:
            return say(chat, "✕ الحساب ديالك محظور من المتجر.")
        if cfg["maintenance"]:
            d = db["drafts"].get(str(chat), {})
            if act == "support":
                pass
            elif not (is_file and "pay" in d):      # someone who already paid can still send the receipt
                return say(chat, "◷ المتجر فالصيانة دابا، رجع من بعد شوية.", [[("▸ الدعم الفني", "support")]])

    if q:
        if msg.get("message_id"):
            EDIT = (chat, msg["message_id"])
        admin_act = act in ("ok", "no", "why") or act.startswith("a_")
        if admin_act:
            if not is_admin(chat):
                return
            if act not in ("a_mc", "a_bcok"):
                db["input"] = {}
            return admin_button(chat, act, arg)
        if is_admin(chat):
            db["input"] = {}
        return customer_button(chat, act, arg)

    if is_admin(chat):
        if text.startswith("/"):
            db["input"] = {}
            if text.startswith("/admin"):
                return admin_home(chat)
            if text.startswith("/cancel"):
                return admin_home(chat)
        elif db["input"]:
            return admin_input(msg)
    if is_file:
        return receipt(msg)
    if text == "حساباتي":
        return mine(chat)
    menu(chat)


def load_all():
    global cfg, db, tpl
    cfg, tpl = load(CFG, None), load(TPL, None)
    if not cfg or not tpl:
        sys.exit("Missing %s or %s. Run: python3 %s --install" % (CFG, TPL, os.path.basename(__file__)))
    db = load(DB, None) or {}
    migrate()


def load_core():
    if not os.path.exists(CORE):
        sys.exit("Core not found: " + CORE)
    spec = importlib.util.spec_from_file_location("core", CORE)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def setup():
    if os.geteuid() != 0 or not os.path.exists(CORE):
        sys.exit("Run as root on a server where install.sh is already installed.")
    os.makedirs(DIR, 0o700, exist_ok=True)
    old = load(CFG, {})
    token = getpass.getpass("Bot token (empty = keep current): ").strip() or old.get("token", "")
    if not token:
        sys.exit("Bot token is required.")
    chat_id = input("Admin Telegram chat ID (empty = keep current): ").strip() or str(old.get("admin", ""))
    if not chat_id.lstrip("-").isdigit():
        sys.exit("Chat ID must be a number.")
    if old:
        backup(CFG)
    new = dict(old, token=token, admin=int(chat_id))     # keeps every other setting
    if not old:
        new["pay"] = {}
        for key, name in PAY.items():
            value = input("Payment details for %s (empty = skip): " % name).strip()
            if value:
                new["pay"][key] = value
    save(CFG, new)
    if not os.path.exists(TPL):
        save(TPL, DEFAULT_TEMPLATES)

    target = DIR + "/eyad_sales_bot.py"
    if os.path.abspath(__file__) != target:
        with open(__file__, "rb") as src:
            data = src.read()
        with open(target + ".tmp", "wb") as dst:
            dst.write(data)
        os.replace(target + ".tmp", target)
    with open(UNIT, "w") as f:
        f.write("[Unit]\nDescription=EYAD TECH sales bot\nAfter=network-online.target\n\n[Service]\n"
                "ExecStart=/usr/bin/python3 %s\nRestart=always\nRestartSec=5\n\n"
                "[Install]\nWantedBy=multi-user.target\n" % target)
    for cmd in (["systemctl", "daemon-reload"], ["systemctl", "enable", "eyad-sales"],
                ["systemctl", "restart", "eyad-sales"]):
        subprocess.run(cmd, check=True)
    print("Done. Send /start to the bot, and /admin from the admin account.")


def run():
    global core
    load_all()
    core = load_core()
    while True:
        try:
            for u in api("getUpdates", offset=db["offset"], timeout=1 if db["broadcast"] else 50):
                db["offset"] = u["update_id"] + 1
                try:
                    handle(u)
                except Exception as e:
                    print("update failed:", type(e).__name__, e, flush=True)
                save(DB, db)
            broadcast_step()
            remind()
            save(DB, db)
        except Exception as e:
            print("poll failed:", type(e).__name__, flush=True)
            time.sleep(10)


if __name__ == "__main__":
    setup() if "--install" in sys.argv else run()
