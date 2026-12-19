import { mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
const visits = [
  [
    '澄湖智造',
    '林悦',
    '夜班投诉容易漏检',
    '白天有主管抽听，晚上的几百通电话，能不能先挑出投诉？',
    '周一核对 30 通脱敏录音的漏检和误报。',
  ],
  [
    '初禾零售',
    '周岚',
    '开店前集中带教',
    '下个月要开六家店，哪有时间让新人一个个跟着老员工学？',
    '先给店长试用退换货场景。',
  ],
  [
    '方屿物流',
    '秦朗',
    '高峰期热线分流',
    '下午四点以后，十个来电里有六个是问快递到哪儿了。',
    '对照物流节点，确认转人工条件。',
  ],
  [
    '溪岸文旅',
    '周岚',
    '旺季重复咨询',
    '接驳车时刻每周都在变，群里每天都有人问。',
    '拿一周咨询记录试算知识库覆盖率。',
  ],
  [
    '北辰精工',
    '秦朗',
    '维修手册版本区分',
    '同一型号有两版主板，找错手册就会拿错零件。',
    '用两批铭牌演示配件检索。',
  ],
  [
    '栖原智能',
    '林悦',
    '跨组转单无人承接',
    '工单退回后，两个小组都以为对方正在跟。',
    '核对工单负责人和超时提醒。',
  ],
  [
    '锦桥印务',
    '林悦',
    '人工查询生产进度',
    '客户一问进度，我们还得有人跑一趟车间。',
    '确认工单能否推送印刷完成通知。',
  ],
  [
    '青川连锁',
    '周岚',
    '接待标准不一致',
    '大家都说三分钟内接待，可每家门店算的起点不一样。',
    '请两位店长独立判断同一段接待录音。',
  ],
]
function page(type, detail) {
  const file = type === '分栏' ? '拜访列表' : '原话列表'
  const first = visits[0]
  return `<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<title>${detail ? '澄湖智造 · 详情' : type === '分栏' ? '列表与详情' : '客户原话'}</title>
<meta name="canvas-width" content="1060"><meta name="canvas-height" content="710">
<meta name="canvas-description" content="${type === '分栏' ? '保留左侧列表，连续查看客户反馈和跟进安排。' : '并排看客户原话，按关注点比较本周拜访。'}">
${type === '原话' && !detail ? '<meta name="canvas-parent" content="拜访列表.html">' : ''}
<style>
*{box-sizing:border-box}body{color:#172842;background:#f2f5fa;margin:0;padding:28px 30px;font:17px/1.65 "Microsoft YaHei",sans-serif}
header,nav,.line{display:flex;align-items:center;justify-content:space-between;gap:10px}h1{font-size:28px;margin:0}small,nav,aside button,button,input{font:15px/1.6 "Microsoft YaHei",sans-serif}small,nav,button{color:#53647c}input{padding:8px 12px;width:290px;border:1px solid #ccd8ea;border-radius:9px}nav{margin:17px 0}button{display:block;background:white;color:inherit;cursor:pointer;border:none;text-align:left}b{color:#254fa9}h2{font-size:23px;margin:0}h3{font-size:17px;margin:20px 0 6px}
a{color:#245bbf;text-decoration:none}a:hover{text-decoration:underline}main{display:grid;grid-template-columns:300px 1fr;background:white;border:1px solid #dee5f0;border-radius:15px;height:543px;overflow:hidden}
aside{padding:10px;overflow:auto;border-right:1px solid #e6ebf3}aside button{padding:13px 16px;width:100%;border-radius:10px}aside strong{font-size:18px;display:block}aside button[aria-pressed=true]{background:#eaf1ff;color:#214fad;box-shadow:inset 3px 0 #3465c9}
aside button:hover{background:#f0f4fc}article{padding:26px 30px;background:white;border-radius:14px}blockquote{margin:14px 0;padding:20px;background:#f2f6ff;border-left:3px solid #7299e2;font-size:19px;border-radius:0 10px 10px 0}p{margin:4px 0 20px}
#cards{display:grid;grid-template-columns:1fr 1fr;gap:14px}#cards article{border:1px solid #dee5f0;padding:19px 22px}#cards h2{font-size:19px}#cards blockquote{font-size:17px;margin:10px 0;padding:11px 15px;min-height:82px}#cards h3{font-size:15px;font-weight:400;color:#566987;margin:0}
#details{margin-top:22px}#details article{min-height:580px;padding:36px 44px}#details blockquote{font-size:22px}#details h3{margin-top:32px}
</style></head><body>
<header><h1>${detail ? '单场复盘' : '拜访复盘'}</h1><small>销售一组 · 示例数据</small></header>
${
  detail
    ? `<div id="details"><a href="${file}.html">← 返回列表</a><article><h2>${first[0]}</h2><p>跟进人 ${first[1]}</p><h3>客户关注点</h3><p>${first[2]}</p><h3>对话片段</h3><blockquote>“${first[3]}”</blockquote><h3>下次跟进</h3><p>${first[4]}</p></article></div>`
    : `<nav><input type="search" id="query" placeholder="搜索客户、销售或原话" aria-label="搜索拜访"><span id="count"></span></nav><div id="result"></div>
<script>
const visits=${JSON.stringify(visits)}, split=${type === '分栏'};
const output=document.getElementById('result'),input=document.getElementById('query');
function card(row){
 const [name,sales,focus,quote,action]=row;
 return '<div class="line"><h2>'+name+'</h2><small>'+sales+'</small></div><h3>'+focus+'</h3><blockquote>“'+quote+'”</blockquote>'+(split?'<h3>下次跟进</h3><p>'+action+'</p>':'')+(name==='澄湖智造'?'<a href="${type}详情.html">查看完整复盘 →</a>':'');
}
function render(){
 const data=visits.filter(v=>v.join(' ').includes(input.value.trim()));
 document.getElementById('count').textContent='本周共 '+data.length+' 场';
 if(!data.length){output.textContent='找不到匹配的拜访，请更换关键词。';return}
 if(!split){output.innerHTML='<div id="cards">'+data.map(v=>'<article>'+card(v)+'</article>').join('')+'</div>';return}
 output.innerHTML='<main><aside>'+data.map(v=>'<button><strong>'+v[0]+'</strong>'+v[2]+'</button>').join('')+'</aside><article></article></main>';
 const btns=output.querySelectorAll('button');
 btns.forEach((btn,i)=>btn.onclick=()=>{btns.forEach(b=>b.setAttribute('aria-pressed',String(b===btn)));output.querySelector('article').innerHTML=card(data[i])});
 btns[0].click();
}
input.oninput=render;render();
</script>`
}
</body></html>`
}
export function demo(dir, multi) {
  mkdirSync(dir, { recursive: false })
  const schemes = (multi ? ['分栏', '原话'] : ['分栏']).map((type) => {
    const pages = [type === '分栏' ? '拜访列表.html' : '原话列表.html', type + '详情.html']
    pages.forEach((f, i) => writeFileSync(join(dir, f), page(type, i === 1), { flag: 'wx' }))
    return { name: type === '分栏' ? '列表与详情' : '原话优先', pages }
  })
  writeFileSync(join(dir, 'review.json'), JSON.stringify({ name: '拜访复盘', schemes }, null, 2), {
    flag: 'wx',
  })
}
