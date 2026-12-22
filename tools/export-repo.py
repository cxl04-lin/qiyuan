# -*- coding: utf-8 -*-
# 导出一份"可以交给别人"的工程副本(zip)。
#
# 为什么要有它:工程目录里混着只在本人电脑上才该有的东西 —— 签名证书和口令、血压计的绑定密钥、
# 小米账号的登录态、后台跑出来的用户资料和照片、几百兆的构建产物和截图。手动压缩整个目录会把这些一起带走
# (2026-12-19 那个 350MB 的整包就是这样)。这个脚本只打包该给外人看的部分,并且导出前会再查一遍密钥的值有没有混在里面。
#
# 用法(在工程根目录):
#     py -3 tools/export-repo.py              生成 <工程的上一级目录>/yian-repo-<日期时间>.zip
#     py -3 tools/export-repo.py --list       只列出会打包哪些东西,不生成文件
#     py -3 tools/export-repo.py --out 某路径.zip
#     py -3 tools/export-repo.py --with-design   连 design-preview/(页面设计稿)也带上
#
# 它做的事:
#   1) 先把开发工作目录里的逻辑用例同步进 tools/tests(node tools/sync-tests.cjs)
#   2) 把开发工作目录里配图的清单和处理脚本同步进 tools/images(只拷小的文本文件,见 sync_images)
#   3) 按下面的规则挑文件(规则和 .gitignore 是一套意思,这里不读 .gitignore,换规则两处一起改;
#      design-preview/ 默认不带,见 OPT_DIRS)
#   4) build-profile.json5 去掉签名配置(证书路径和口令是你电脑上的,别人用不了)
#   5) 拿本机的密钥值在要打包的文本文件里搜一遍,搜到就中止
#   6) 打成 zip,顶层目录叫 yian/
import argparse
import json
import os
import re
import subprocess
import sys
import time
import zipfile

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TOOLS)
TOP = 'yian'                      # zip 里的顶层目录名
WORKSPACE = '%P%'                 # 开发时的工作目录(整份不打包)

# 整个目录都不要的(名字匹配,任何一层)
# (.venv / venv:按 README 在工程根目录建的虚拟环境(取血压计密钥那一步),几千个文件,和 .gitignore 一样不带)
SKIP_DIRS = {'.git', '.idea', '.hvigor', '.sign', '.ohos', '.workbuddy', '.cxx', '.preview', '.zcode', '.vscode',
             'backup', 'dist', 'build', 'oh_modules', 'node_modules', '__pycache__', '.venv', 'venv', WORKSPACE}
# 只在某个位置才不要的目录、文件(相对工程根;一律用正斜杠写,和下面 rel() 的写法对得上)
SKIP_REL_DIRS = {'server/photos', 'server/backup', 'server/logs'}
# 默认不打包、加 --with-design 才带上的目录(和源码无关的大东西)
OPT_DIRS = {'design-preview': '页面设计稿(网页预览 + 导出的图片)'}
with_opt = False
# 不要的文件:按名字
SKIP_FILES = {'local.properties', '.DS_Store', 'Thumbs.db', "'"}
# 密钥 / 登录态(只在本机)
SECRET_FILES = {'bp_bindkey.txt', 'mikey-auth.json', 'mikey-login-qr.png', 'mikey-login-url.txt', '.env'}
# 不要的文件:按后缀
SKIP_SUFFIX = {'.log', '.pyc', '.p12', '.p7b', '.cer', '.csr', '.pem', '.key', '.keystore'}
# 只在某个位置才不要的文件
SKIP_REL_FILES = {'server/data.json'}
# 做密钥检查时当文本读的后缀
TEXT_SUFFIX = {'.ets', '.ts', '.js', '.cjs', '.mjs', '.json', '.json5', '.md', '.txt', '.py', '.sh', '.bat',
               '.ps1', '.html', '.css', '.xml', '.yml', '.yaml', '.ini', '.cfg', '.properties'}


def rel(p):
    return os.path.relpath(p, ROOT)


def wanted(path, is_dir):
    r = rel(path).replace(os.sep, '/')
    name = os.path.basename(path)
    if is_dir:
        if r in OPT_DIRS and not with_opt:
            return False
        if name in SKIP_DIRS or r in SKIP_REL_DIRS:
            return False
        return True
    if name in SKIP_FILES or name in SECRET_FILES or r in SKIP_REL_FILES:
        return False
    if os.path.splitext(name)[1].lower() in SKIP_SUFFIX:
        return False
    return True


def collect():
    """按规则挑出来的文件列表(绝对路径)。build-profile.json5 另外处理,不在这里读内容"""
    out = []
    for dp, dns, fns in os.walk(ROOT):
        dns[:] = sorted(d for d in dns if wanted(os.path.join(dp, d), True))
        for fn in sorted(fns):
            p = os.path.join(dp, fn)
            if wanted(p, False):
                out.append(p)
    return out


def sync_tests():
    """把工作目录里的用例同步进 tools/tests(工作目录不在 — 比如是在别人导出的副本里 — 就跳过)"""
    ws = os.path.join(ROOT, WORKSPACE)
    script = os.path.join(TOOLS, 'sync-tests.cjs')
    if not os.path.isdir(ws) or not os.path.exists(script):
        return '工作目录不在,跳过同步用例'
    try:
        r = subprocess.run(['node', script], cwd=TOOLS, capture_output=True, text=True, encoding='utf-8', timeout=120)
    except Exception as e:   # 没装 node 之类
        return '同步用例没跑成(' + str(e).split('\n')[0][:80] + ')'
    if r.returncode != 0:
        raise SystemExit('同步用例失败:\n' + (r.stdout or '') + (r.stderr or ''))
    return '用例已同步'


def sync_images():
    """把工作目录里配图的清单和处理脚本同步进 tools/images。
    只拷小的文本文件(*.py / *.cjs / *.json / *.md,单个不超过 512KB),原图和出好的图都不拷。
    茶饮配图在 care-photos(install-roundN.cjs + 每一版的 roundN/),药盒照在 yangsheng/medbox。
    装图脚本里写死的工程路径改成"从 tools/images 往上找";改不了的在结果里提醒一句。"""
    ws = os.path.join(ROOT, WORKSPACE)
    tea = os.path.join(ws, 'care-photos')
    box = os.path.join(ws, 'yangsheng', 'medbox')
    if not os.path.isdir(tea) and not os.path.isdir(box):
        return '工作目录不在,跳过同步配图脚本'
    text_ext = ('.py', '.cjs', '.json', '.md')
    media_expr = "path.join(HERE, '..', '..', '..', 'entry', 'src', 'main', 'resources', 'base', 'media')"
    ets_line = ("ETS = os.path.join(HERE, '..', '..', '..', 'entry', 'src', 'main', 'ets', 'common', 'MedPics.ets')"
                '   # 从这个文件往上三层是工程根')

    def fix_media(text):
        # 两种写法:path.join(HERE, '..', '..', 'entry', …) 或写死的 'D:/…/entry/src/main/resources/base/media'
        a = re.subn(r"path\.join\(HERE,\s*(?:'\.\.',\s*)+'entry'", lambda m: media_expr, text)
        b = re.subn(r"(?m)^(const MEDIA\s*=\s*)'[^']*entry/src/main/resources/base/media'",
                    lambda m: m.group(1) + media_expr, a[0])
        return b[0], a[1] + b[1] > 0

    def fix_ets(text):
        new, k = re.subn(r"(?m)^ETS\s*=.*$", lambda m: ets_line, text)
        return new, k > 0

    jobs = []      # (源文件, 目标文件, 修正函数或 None)
    if os.path.isdir(tea):
        dst_tea = os.path.join(TOOLS, 'images', 'tea')
        for fn in sorted(os.listdir(tea)):
            # 只收 install-roundN.cjs;最早那个 install-photos.cjs 是已经作废的第一版装图脚本(会把它那套图写进工程),不收
            if fn.startswith('install-round') and fn.endswith('.cjs'):
                jobs.append((os.path.join(tea, fn), os.path.join(dst_tea, fn), fix_media))
        if os.path.exists(os.path.join(tea, 'manifest.json')):
            jobs.append((os.path.join(tea, 'manifest.json'), os.path.join(dst_tea, 'round1-manifest.json'), None))
        for dn in sorted(os.listdir(tea)):
            d = os.path.join(tea, dn)
            if not (os.path.isdir(d) and dn.startswith('round')):
                continue
            for sub in ('', 'tools'):
                sd = os.path.join(d, sub)
                if not os.path.isdir(sd):
                    continue
                for fn in sorted(os.listdir(sd)):
                    p = os.path.join(sd, fn)
                    if os.path.isfile(p) and os.path.splitext(fn)[1].lower() in text_ext:
                        jobs.append((p, os.path.join(dst_tea, dn, sub, fn), None))
    if os.path.isdir(box):
        dst_box = os.path.join(TOOLS, 'images', 'medbox')
        for fn in ('boxshot.py', 'gen_ets.py'):
            if os.path.exists(os.path.join(box, fn)):
                jobs.append((os.path.join(box, fn), os.path.join(dst_box, fn), fix_ets if fn == 'gen_ets.py' else None))
        if os.path.exists(os.path.join(box, 'shot', 'manifest.json')):
            jobs.append((os.path.join(box, 'shot', 'manifest.json'), os.path.join(dst_box, 'manifest.json'), None))

    n = 0
    warn = []
    for src, dst, fix in jobs:
        try:
            if os.path.getsize(src) > 512 * 1024:
                continue
            text = open(src, encoding='utf-8').read()
        except (OSError, UnicodeDecodeError):
            continue
        if fix:
            text, ok = fix(text)
            if not ok:
                warn.append(rel(dst))
        text = text.replace('\r\n', '\n')
        try:
            old = open(dst, encoding='utf-8').read()
        except OSError:
            old = None
        if old != text:
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            open(dst, 'w', encoding='utf-8', newline='\n').write(text)
        n += 1
    out = '配图脚本已同步(%d 个文件)' % n
    if warn:
        out += ';这些文件里写死的路径没能自动改,请手动看一眼:' + '、'.join(warn)
    return out


def strip_signing():
    """build-profile.json5 的签名配置清空(和新建工程的模板一样留一个空数组),返回新的文本。
    products 里的 signingConfig 名字照旧留着:在 DevEco Studio 里勾上自动签名,它会把同名的那一项填回来"""
    p = os.path.join(ROOT, 'build-profile.json5')
    src = open(p, encoding='utf-8').read()
    try:
        data = json.loads(src)
    except ValueError:
        raise SystemExit('build-profile.json5 不是标准 JSON,没法自动去掉签名配置;请手动删掉 signingConfigs 再导出')
    app = data.get('app', {})
    app['signingConfigs'] = []
    text = json.dumps(data, ensure_ascii=False, indent=2) + '\n'
    if 'Password' in text or '.ohos' in text or re.search(r'"signingConfigs":\s*\[\s*\{', text):
        raise SystemExit('build-profile.json5 里还有签名相关的内容,已中止')
    return text


def local_secrets():
    """本机密钥的值(只在内存里用来搜,不打印):血压计密钥、小米登录态里的长串、签名口令"""
    vals = set()
    ws = os.path.join(ROOT, WORKSPACE)
    try:
        for line in open(os.path.join(ws, 'bp_bindkey.txt'), encoding='utf-8'):
            m = re.match(r'\s*key\s*=\s*(\S{16,})', line)
            if m:
                vals.add(m.group(1))
    except OSError:
        pass
    for name in (os.path.join(ws, 'mikey-auth.json'),):
        try:
            def walk(o):
                if isinstance(o, dict):
                    for v in o.values():
                        walk(v)
                elif isinstance(o, list):
                    for v in o:
                        walk(v)
                elif isinstance(o, str) and len(o) >= 16:
                    vals.add(o)
            walk(json.load(open(name, encoding='utf-8')))
        except (OSError, ValueError):
            pass
    for name in (os.path.join(ROOT, 'build-profile.json5'), os.path.join(ROOT, '.sign', 'sign-config.json5')):
        try:
            vals.update(re.findall(r'"(?:keyPassword|storePassword)"\s*:\s*"([^"]{8,})"', open(name, encoding='utf-8').read()))
        except OSError:
            pass
    return vals


def check_secrets(files, extra):
    """在这些文件(以及 extra: {相对路径: 文本})里找密钥的值。返回出问题的相对路径列表"""
    vals = local_secrets()
    bad = []
    if not vals:
        return bad
    def has(text):
        return any(v in text for v in vals)
    for r, text in extra.items():
        if has(text):
            bad.append(r)
    for p in files:
        if os.path.splitext(p)[1].lower() not in TEXT_SUFFIX:
            continue
        try:
            if os.path.getsize(p) > 4 * 1024 * 1024:
                continue
            if has(open(p, encoding='utf-8', errors='replace').read()):
                bad.append(rel(p))
        except OSError:
            pass
    return bad


def summarize(files):
    """顶层各有几个文件、多大 → [(名字, 个数, 字节)]"""
    agg = {}
    for p in files:
        top = rel(p).replace(os.sep, '/').split('/')[0]
        n, b = agg.get(top, (0, 0))
        agg[top] = (n + 1, b + os.path.getsize(p))
    return sorted(agg.items(), key=lambda kv: kv[0].lower())


def main():
    ap = argparse.ArgumentParser(description='导出一份可以交给别人的工程副本(zip)')
    ap.add_argument('--list', action='store_true', help='只列出会打包哪些东西,不生成文件')
    ap.add_argument('--out', help='zip 存到哪里(默认在工程的上一级目录)')
    ap.add_argument('--no-sync', action='store_true', help='不先同步 tools/tests 里的用例和 tools/images 里的配图脚本')
    ap.add_argument('--with-design', action='store_true', help='把 design-preview/(页面设计稿,几十 MB)也打包;默认不带')
    a = ap.parse_args()
    global with_opt
    with_opt = a.with_design

    if not a.no_sync:
        print(sync_tests())
        print(sync_images())
    if not with_opt:
        for name, what in OPT_DIRS.items():
            if os.path.isdir(os.path.join(ROOT, name)):
                print('不带 %s/(%s;要带就加 --with-design)' % (name, what))

    profile_text = strip_signing()
    files = [p for p in collect() if rel(p) != 'build-profile.json5']
    bad = check_secrets(files, {'build-profile.json5': profile_text})
    if bad:
        print('!! 这些文件里有本机的密钥 / 登录态 / 签名口令的值,已中止,先处理它们再导出:')
        for b in bad:
            print('   ' + b)
        raise SystemExit(2)
    print('密钥检查:要打包的文件里没有本机的密钥值')

    total = sum(os.path.getsize(p) for p in files) + len(profile_text.encode('utf-8'))
    print('\n会打包这些(顶层目录 / 文件,个数,大小):')
    for name, (n, b) in summarize(files):
        print('   %-28s %5d 个  %8.1f MB' % (name, n, b / 1e6))
    print('   %-28s %5d 个  %8.1f MB' % ('合计', len(files) + 1, total / 1e6))

    if a.list:
        return
    out = a.out or os.path.join(os.path.dirname(ROOT), 'yian-repo-%s.zip' % time.strftime('%Y%m%d-%H%M'))
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
        z.writestr(TOP + '/build-profile.json5', profile_text)
        for p in files:
            z.write(p, TOP + '/' + rel(p).replace(os.sep, '/'))
    print('\n已导出:' + out + '(%.1f MB)' % (os.path.getsize(out) / 1e6))
    print('交仓库 / 上传压缩包就用这一个;别再手动压缩整个工程目录。')


if __name__ == '__main__':
    try:
        sys.stdout.reconfigure(encoding='utf-8')
    except Exception:
        pass
    main()
