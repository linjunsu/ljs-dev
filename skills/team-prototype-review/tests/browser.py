"""Desktop acceptance for an unpacked skill. Uses a disposable loopback project."""
import os
import subprocess
import tempfile
from contextlib import contextmanager
from pathlib import Path
from playwright.sync_api import sync_playwright, expect

CLI = Path(__file__).resolve().parents[1] / "scripts" / "review.mjs"
flags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
errors = []


def run(*args):
    return subprocess.check_output(["node", str(CLI), *map(str, args)], encoding="utf-8", creationflags=flags)


@contextmanager
def host(directory, *opts):
    proc = subprocess.Popen(["node", str(CLI), "serve", str(directory), *opts],
                            stdout=subprocess.PIPE, encoding="utf-8", creationflags=flags)
    try:
        url = proc.stdout.readline().strip()
        assert url.startswith("http://")
        yield url
    finally:
        proc.terminate()
        proc.wait(timeout=5)


def person(browser, url, name, offline=False):
    ctx=browser.new_context(locale="zh-CN", offline=offline, viewport={"width":1440, "height":900})
    p=ctx.new_page()
    p.set_default_timeout(4400)
    p.on("pageerror", lambda e:errors.append(str(e)))
    p.goto(url)
    p.locator("#name").fill(name)
    p.locator("#naming button.primary").click()
    if not offline:
        expect(p.locator("#connection")).to_have_text("已同步")
    return p


def proto(p):
    return p.frame_locator("#surface iframe")


def mark(p,target,body,area=True):
    p.locator("#annotate").click()
    expect(p.locator("#glass")).to_be_visible()
    r=target.bounding_box()
    assert r and r["width"]>15 and r["height"]>10
    x,y=r["x"],r["y"]
    if area:
        p.mouse.move(x+r["width"]-2,y+r["height"]-2)
        p.mouse.down()
        p.mouse.move(x+2,y+2,steps=12)
        p.mouse.up()
    else:
        p.mouse.click(x+r["width"]/2,y+r["height"]/2)
    expect(p.locator("#draftTitle")).to_have_text("区域批注" if area else "元素批注")
    p.locator("#body").fill(body)
    expect(p.locator("#draftShot img")).to_be_visible(timeout=8000)
    assert p.locator("#draftShot img").evaluate("i=>i.naturalWidth>24 && i.naturalHeight>20")


def submit(p):
    p.locator("#submit").click()
    expect(p.locator("#composer")).to_be_hidden()


def assert_aligned(p,target):
    rect=target.bounding_box()
    box=p.locator("#marks .marker.chosen").bounding_box()
    assert rect and box, (rect,box)
    for prop in ["x","y","width","height"]:
        assert abs(rect[prop]-box[prop])<6, (prop,rect,box)


def single(browser, folder, home, options):
    with host(folder,*options) as url:
        a=person(browser,url,"林悦")
        b=person(browser,url,"周岚")
        expect(a.locator("#field")).to_be_hidden()
        expect(a.locator("#surface iframe")).to_be_visible()
        expect(a.locator("#scheme")).to_be_hidden()
        expect(a.locator("#page")).to_be_visible()
        quote=proto(a).locator("blockquote")
        mark(a,quote,"保留原话，突出投诉这两个字")
        search=proto(b).locator("input")
        mark(b,search,"加上快捷键",False)
        submit(a)
        expect(b.locator(".thread")).to_have_count(1)
        expect(b.locator("#body")).to_have_value("加上快捷键")
        submit(b)
        for page in [a,b]:
            expect(page.locator(".thread")).to_have_count(2)
            expect(page.locator("#marks .marker")).to_have_count(2)
            assert len(set(page.locator(".by .index").evaluate_all("els=>els.map(e=>getComputedStyle(e).backgroundColor)")))==2
        assert_aligned(a,quote)
        assert_aligned(b,search)
        a.locator("#pinsToggle").click()
        expect(a.locator("#marks .marker")).to_have_count(0)
        a.locator("#pinsToggle").click()
        a.locator("#owner").select_option("周岚")
        expect(a.locator(".thread")).to_have_count(1)
        expect(a.locator(".thread .comment")).to_have_text("加上快捷键")
        expect(a.locator(".thread").get_by_text("删除")).to_have_count(0)
        a.locator(".thread").get_by_text("回复").click()
        a.locator("#body").fill("支持 Ctrl+K")
        submit(a)
        expect(b.locator(".reply")).to_contain_text("支持 Ctrl+K")
        a.locator(".thread").get_by_text("解决",exact=True).click()
        b.locator("#status").select_option("done")
        expect(b.locator(".thread")).to_have_count(1)
        b.locator(".thread").get_by_text("重新打开").click()
        expect(b.locator(".thread")).to_have_count(0)
        b.locator("#status").select_option("any")
        b.locator(".thread").first.get_by_text("编辑").click()
        b.locator("#body").fill("搜索支持键盘操作")
        submit(b)
        expect(a.locator(".comment")).to_have_text("搜索支持键盘操作")
        a.locator("#owner").select_option("")
        proto(a).locator("article a").click()
        expect(proto(a).locator("h1")).to_have_text("单场复盘")
        expect(proto(b).locator("h1")).to_have_text("拜访复盘")
        expect(a.locator("#marks .marker")).to_have_count(0)
        a.locator(".thread").last.locator(".jump").click()
        expect(proto(a).locator("h1")).to_have_text("拜访复盘")
        expect(a.locator("#marks .marker")).to_have_count(2)
        assert_aligned(a,proto(a).locator("blockquote"))
        rail=proto(a).locator("aside")
        rail.hover()
        a.mouse.wheel(0,740)
        a.wait_for_timeout(250)
        assert rail.evaluate("e=>e.scrollTop")>70
        last=rail.locator("button").last
        mark(a,last,"最后一项",False)
        submit(a)
        assert_aligned(a,last)
        rail.hover()
        a.mouse.wheel(0,-740)
        a.wait_for_timeout(200)
        expect(a.locator("#marks .marker.chosen")).to_have_count(0)
        a.locator(".thread .jump").first.click()
        expect(a.locator("#marks .marker.chosen")).to_have_count(1)
        assert_aligned(a,last)
        a.on("dialog",lambda d:d.accept())
        a.locator(".thread").first.get_by_text("删除").click()
        expect(b.locator(".thread")).to_have_count(2)
        a.reload()
        expect(a.locator("#rename")).to_have_text("林悦")
        expect(a.locator(".thread")).to_have_count(2)
        with a.expect_download() as ev:
            a.locator("#send").click()
            a.locator("#download").click()
        file=home/"快照.html"
        ev.value.save_as(file)
        assert url not in file.read_text(encoding="utf-8")
        snapshot=person(browser,file.as_uri(),"小许",True)
        expect(snapshot.locator(".thread")).to_have_count(2)
        expect(snapshot.locator("#marks .marker")).to_have_count(2)
        snapshot.context.close()
        out=home/"意见.md"
        run("feedback",folder,"--out",out)
        md=out.read_text(encoding="utf-8")
        assert "Ctrl+K" in md and "框选" in md and "搜索支持键盘操作" in md
        assert len(list((home/"意见-截图").glob("*.jpg")))==2
        page=folder/"拜访列表.html"
        page.write_text(page.read_text(encoding="utf-8").replace("拜访复盘","本周拜访"),encoding="utf-8")
        run("publish",folder)
        expect(a.locator("#version option")).to_have_count(2)
        a.locator("#version").select_option("2")
        expect(proto(a).locator("h1")).to_have_text("本周拜访")
        expect(a.locator(".thread")).to_have_count(0)
        expect(b.locator(".thread")).to_have_count(2)
        a.locator("#version").select_option("1")
        expect(a.locator(".thread")).to_have_count(2)
        a.context.close()
        b.context.close()
    assert "搜索支持键盘操作" in run("feedback",folder,"--version","1")
    print("live: shared notes, screenshots, independent navigation, nested scroll, edits, replies, versions OK")


def compare(browser,folder,home):
    first=home/"备选.html"
    run("export",folder,"--out",first)
    p=person(browser,first.as_uri(),"周岚",True)
    expect(p.locator(".tile")).to_have_count(2)
    assert p.locator("#world svg path").count()>0
    p.locator(".tile").first.get_by_text("采纳").click()
    expect(p.locator(".tile").first).to_have_class("tile adopt")
    prior=p.locator("#scale").inner_text()
    p.mouse.move(720,332)
    p.mouse.wheel(0,-160)
    p.wait_for_timeout(180)
    assert prior!=p.locator("#scale").inner_text()
    p.locator("#fit").click()
    p.locator(".thumb").last.dblclick()
    expect(proto(p).locator("#cards article")).to_have_count(8)
    p.mouse.move(780,490)
    p.mouse.wheel(0,540)
    p.wait_for_timeout(300)
    assert proto(p).locator("body").evaluate("()=>window.scrollY")>40
    target=proto(p).locator("#cards article blockquote").last
    mark(p,target,"报价原话",True)
    submit(p)
    assert_aligned(p,target)
    p.keyboard.press("Escape")
    expect(p.locator("#field")).to_be_visible()
    p.locator(".thumb").last.dblclick()
    expect(p.locator(".thread")).to_have_count(1)
    p.locator(".jump").click()
    expect(p.locator("#marks .chosen")).to_have_count(1)
    assert_aligned(p,target)
    with p.expect_download() as result:
        p.locator("#save").click()
    saved=home/"离线回传.html"
    result.value.save_as(saved)
    p.context.close()
    p=person(browser,saved.as_uri(),"同事",True)
    p.locator("#toggle").click()
    p.locator(".jump").click()
    expect(p.locator("#marks .chosen")).to_have_count(1)
    expect(p.locator(".thread img")).to_be_visible()
    p.context.close()
    assert "报价原话" in run("feedback",saved)
    print("offline: variants, decisions, wiring, zoom, page scroll, reopen, feedback OK")


def run_all():
    with tempfile.TemporaryDirectory(prefix="review-ui-") as temp,sync_playwright() as pw:
        source=Path(temp)
        browser=pw.chromium.launch()
        a,b=source/"单方案",source/"多方案"
        run("demo",a)
        run("demo",b,"--multi")
        opts=["--lan",os.environ["REVIEW_TEST_LAN"]] if os.environ.get("REVIEW_TEST_LAN") else []
        single(browser,a,source,opts)
        compare(browser,b,source)
        browser.close()
    assert not errors, errors


if __name__=="__main__":
    run_all()

