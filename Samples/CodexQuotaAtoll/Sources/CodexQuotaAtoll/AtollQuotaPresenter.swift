import AppKit
import AtollExtensionKit
import CodexQuotaCore
import CoreGraphics
import Foundation

@MainActor
final class AtollQuotaPresenter {
    static let experienceID = "codex-dashboard"
    static let legacyActivityID = "codex-quota"
    static let actionActivityID = "codex-action-required"
    static let completionActivityID = "codex-task-completed"

    private let rpc = AtollRPCClient()
    private let preferences: CodexDashboardPreferences
    private let bridgePort: UInt16
    private let bridgeCredentials: CodexDashboardBridgeCredentials
    private var actionAlertKey: String?
    private var outcomeKey: String?
    private var activeOutcomeID: String?
    private let failureActivityID = "codex-turn-failed"
    private var canSoundAfter = Date().addingTimeInterval(6)
    private var wakeObservers: [NSObjectProtocol] = []
    private let usageIndicators = CodexUsageIndicators()
    private lazy var badge = codexIcon()
    private var lastDescriptor: AtollNotchExperienceDescriptor?

    var isAtollInstalled: Bool { AtollClient.shared.isAtollInstalled }

    init(
        preferences: CodexDashboardPreferences,
        bridgeCredentials: CodexDashboardBridgeCredentials,
        bridgePort: UInt16 = CodexInteractionServer.port.rawValue
    ) {
        self.bridgePort = bridgePort
        self.preferences = preferences
        self.bridgeCredentials = bridgeCredentials
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            wakeObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.canSoundAfter = Date().addingTimeInterval(6) }
            })
        }
    }

    func requestAuthorization() async throws -> Bool { try await rpc.requestAuthorization() }

    func removeLegacyActivity() async {
        try? await rpc.dismiss(activityID: Self.legacyActivityID)
        try? await rpc.dismiss(activityID: Self.actionActivityID)
        try? await rpc.dismiss(activityID: Self.completionActivityID)
        try? await rpc.dismiss(activityID: failureActivityID)
    }

    func show(_ snapshot: CodexDashboardSnapshot) async throws {
        let descriptor = makeDescriptor(snapshot)
        if descriptor != lastDescriptor {
            do { try await rpc.update(descriptor) }
            catch { try await rpc.present(descriptor) }
            lastDescriptor = descriptor
        }
        await maintain(snapshot)
    }

    func maintain(_ snapshot: CodexDashboardSnapshot) async {
        await updateActionAlert(snapshot)
        await updateOutcomeAlert(snapshot)
        let hasAlert = actionAlertKey != nil || activeOutcomeID != nil
        await usageIndicators.update(quota: snapshot.visibleQuota(),
                                     menuBarEnabled: preferences.isEnabled(.menuBarUsage),
                                     collapsedEnabled: preferences.isEnabled(.collapsedUsage),
                                     deferToAlert: hasAlert)
    }

    func close() async {
        for observer in wakeObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        wakeObservers.removeAll()
        await usageIndicators.stop()
        await rpc.close()
    }

    private func makeDescriptor(_ snapshot: CodexDashboardSnapshot) -> AtollNotchExperienceDescriptor {
        let appearance = AtollWidgetAppearanceOptions(
            tintColor: preferences.accentTheme.atollColor,
            tintOpacity: 0.025,
            enableGlassHighlight: false,
            border: AtollWidgetBorderStyle(color: .white, opacity: 0, width: 0)
        )
        let webContent = AtollWidgetWebContentDescriptor(
            html: dashboardHTML(),
            preferredHeight: 236,
            isTransparent: true,
            allowLocalhostRequests: true,
            allowRemoteRequests: false
        )
        let tab = AtollNotchExperienceDescriptor.TabConfiguration(
            title: "Codex",
            iconSymbolName: "circle.hexagongrid.fill",
            badgeIcon: badge,
            preferredHeight: 352,
            appearance: appearance,
            sections: [],
            webContent: webContent,
            allowWebInteraction: true,
            contentLayout: .contentOnly,
            footnote: nil
        )
        return AtollNotchExperienceDescriptor(
            id: Self.experienceID,
            bundleIdentifier: AtollRPCClient.bundleIdentifier,
            priority: .normal,
            accentColor: color(for: snapshot.visibleQuota()?.lowestRemainingPercent ?? 100),
            metadata: metadata(for: snapshot),
            tab: tab,
            minimalistic: nil,
            durationHint: nil
        )
    }

    func dashboardHTML() -> String {
        let theme = preferences.accentTheme
        let size = preferences.textSize
        return """
        <!doctype html><html data-accent="\(theme.rawValue)"><head><meta name="viewport" content="width=device-width,initial-scale=1"><style>
        :root{color-scheme:dark;--accent:\(theme.cssColor);--scale:\(size.cssScale);--ink:#f7f6fa;--muted:#a09ca8;--dim:#66616d;--line:rgba(255,255,255,.055);--panel:rgba(10,10,13,.96)}
        :root[data-accent=lavender]{--accent:#8f7dff}:root[data-accent=ocean]{--accent:#55b8ff}:root[data-accent=mint]{--accent:#5de6a0}:root[data-accent=rose]{--accent:#ff79a8}:root[data-accent=amber]{--accent:#ffb84d}
        *{box-sizing:border-box}html,body{margin:0;width:100%;height:236px;overflow:hidden;background:transparent;color:var(--ink);font-family:ui-monospace,"SFMono-Regular",Menlo,monospace;font-size:calc(10px*var(--scale));-webkit-font-smoothing:antialiased}button{font:inherit;color:inherit}.shell{height:236px;background:linear-gradient(180deg,rgba(15,14,18,.98),var(--panel));overflow:hidden}.top{height:31px;display:flex;align-items:center;gap:12px;padding:0 9px;border-bottom:1px solid var(--line)}
        .mark{width:14px;height:14px;display:grid;grid-template-columns:repeat(5,2px);grid-auto-rows:2px;gap:1px;transform:rotate(45deg);color:var(--accent)}.mark i{background:currentColor}.mark i:nth-child(even){opacity:.25}.quotas{display:flex;gap:13px;min-width:0}.quota{display:flex;align-items:baseline;gap:5px;white-space:nowrap}.quota label{font-size:calc(8px*var(--scale));font-weight:800;color:var(--muted)}.quota b{font-size:calc(11px*var(--scale));color:var(--accent);font-variant-numeric:tabular-nums}.quota time{font-size:calc(7px*var(--scale));color:var(--dim)}.fresh{margin-left:auto;font-size:calc(7px*var(--scale));color:var(--dim);white-space:nowrap}.fresh:before{content:"";display:inline-block;width:4px;height:4px;margin:0 5px 1px 0;background:#5de6a0;box-shadow:0 0 5px #5de6a0}.gear{width:18px;height:18px;border:0;background:transparent;padding:0;cursor:pointer;color:var(--dim);font-size:13px}.gear:hover{color:var(--accent)}
        .body{height:205px;overflow-y:auto;overscroll-behavior:contain;padding:5px 7px 10px;scrollbar-width:none}.body::-webkit-scrollbar{display:none}.loading,.empty{height:100%;display:grid;place-items:center;color:var(--dim);font-size:calc(9px*var(--scale));letter-spacing:.08em}.card{position:relative;padding:7px 7px 8px;background:rgba(255,255,255,.018);margin-bottom:5px}.card:before{content:"";position:absolute;left:0;top:7px;bottom:7px;width:2px;background:var(--state,var(--accent))}.head{display:flex;align-items:center;gap:7px;min-width:0}.state{width:16px;height:16px;display:grid;grid-template-columns:repeat(5,2px);grid-auto-rows:2px;gap:1px;place-content:center;color:var(--state)}.state i{width:2px;height:2px;background:currentColor;opacity:.08}.state i.on{opacity:1}.working .state i.on{animation:blink 1s steps(2,end) infinite}@keyframes blink{50%{opacity:.25}}.title{flex:1;min-width:0;font-size:calc(11px*var(--scale));font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.chip{font-size:calc(7px*var(--scale));padding:2px 4px;background:rgba(255,255,255,.05);color:var(--muted);white-space:nowrap}.age{font-size:calc(7px*var(--scale));color:var(--dim);white-space:nowrap}
        .activity{display:flex;gap:7px;margin:7px 0 3px 23px;color:var(--muted);line-height:1.35;font-size:calc(9px*var(--scale))}.activity .spark{color:var(--accent);flex:0 0 auto}.activity span:last-child{display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}.tasks{margin:6px 0 0 23px;padding-top:5px;border-top:1px solid var(--line)}.tasks h4{margin:0 0 4px;font-size:calc(8px*var(--scale));color:var(--dim);letter-spacing:.06em}.task{display:flex;gap:6px;align-items:flex-start;min-height:16px;font-size:calc(8px*var(--scale));color:var(--muted)}.task i{font-style:normal;color:var(--accent)}.task.done{opacity:.55}.task.done span{text-decoration:line-through}.question{margin:7px 0 0 23px;padding:6px 7px;background:color-mix(in srgb,var(--accent) 10%,transparent)}.question b{display:block;font-size:calc(8px*var(--scale));color:var(--accent);margin-bottom:3px}.question p{margin:0 0 5px;font-size:calc(9px*var(--scale));line-height:1.35}.options{display:flex;flex-wrap:wrap;gap:4px}.option{border:0;background:rgba(255,255,255,.08);padding:4px 6px;cursor:pointer;font-size:calc(8px*var(--scale))}.option:hover{background:var(--accent);color:#0b0a0d}
        .complete{--state:#5de6a0;cursor:pointer}.complete .result{margin:5px 0 0 23px;color:var(--muted);font-size:calc(9px*var(--scale));white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.historyToggle{width:100%;height:26px;border:0;background:transparent;display:flex;align-items:center;gap:7px;padding:0 7px;color:var(--muted);cursor:pointer;font-size:calc(8px*var(--scale));border-bottom:1px solid var(--line)}.historyToggle:hover{color:var(--ink)}.historyToggle .arrow{color:var(--accent)}.historyToggle .count{margin-left:auto;color:var(--dim)}.history{display:none}.history.open{display:block}.session{width:100%;height:42px;border:0;background:transparent;display:flex;align-items:center;gap:7px;padding:3px 7px;text-align:left;cursor:pointer;border-bottom:1px solid var(--line)}.session:hover{background:rgba(255,255,255,.035)}.sessionDetail{width:100%;height:84px;overflow:hidden;border:0;text-align:left;padding-bottom:19px}.sessionDetail .result{white-space:normal;line-height:1.4;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical}.sessionDetail .openHint{position:absolute;left:30px;right:7px;bottom:5px;background:#0e0d11;color:var(--accent);font-size:calc(7px*var(--scale))}.copy{flex:1;min-width:0}.copy b{display:block;font-size:calc(10px*var(--scale));white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.copy small{display:flex;gap:5px;margin-top:3px;font-size:calc(7px*var(--scale));color:var(--dim)}.copy em{font-style:normal;color:var(--status)}.speed{white-space:nowrap}.loader{height:18px;display:none;place-items:center;color:var(--accent);font-size:8px}.loader.on{display:grid}
        .palette{display:none;position:absolute;z-index:9;right:7px;top:27px;padding:7px;background:#151319;box-shadow:0 8px 24px #000;gap:6px;align-items:center}.palette.open{display:flex}.swatch{width:13px;height:13px;border:0;padding:0;cursor:pointer}.swatch.active{outline:1px solid #fff;outline-offset:2px}.font{height:18px;border:0;background:rgba(255,255,255,.07);padding:0 5px;cursor:pointer;font-size:9px}.font.active{background:var(--accent);color:#0b0a0d}.toast{display:none;position:absolute;left:50%;bottom:8px;transform:translateX(-50%);background:#242029;color:#fff;padding:5px 8px;font-size:8px;z-index:12}.toast.on{display:block}
        .palette.open{display:grid;min-width:220px;max-height:202px;overflow:auto;border-radius:7px;color:var(--ink)}
        .palette .appearance{display:flex;align-items:center;gap:5px;padding:3px}
        .palette label{display:flex;gap:6px;align-items:center;padding:2px 3px;cursor:pointer}
        .palette input{accent-color:var(--accent)}.fresh[data-stale=true]:before{background:#ffb84d}
        .subtask{margin-left:12px!important;border-left:2px solid var(--accent)}
        .lineage{font-size:calc(8px*var(--scale));color:var(--muted);margin:3px 0 1px 23px}
        .handoff{border:0;background:rgba(255,255,255,.09);color:var(--ink);padding:4px 7px;cursor:pointer;font:inherit}
        </style></head><body><main class="shell"><header class="top" onclick="openQuota()"><span class="mark"><i></i><i></i><i></i><i></i><i></i><i></i><i></i><i></i></span><div class="quotas" id="quotas"></div><span class="fresh" id="fresh">CACHE</span><button class="gear" onclick="togglePalette(event)" aria-label="Display settings">⚙</button></header><div class="palette" id="palette"><div class="appearance">\(paletteHTML(active: theme)) \(fontPaletteHTML(active: size))</div>\(displayOptionsHTML())</div><section class="body" id="body"><div class="loading">CONNECTING TO CODEX…</div></section><div class="toast" id="toast">ANSWER COPIED · PASTE IN CODEX</div></main>
        <script>
        const bridge='http://127.0.0.1:\(bridgePort)',token='\(bridgeCredentials.token)',body=document.getElementById('body');let shown=0,total=0,loading=false,historyOpen=false,lastMode='',expandedSessionID=null,lastCompletionID=null;
        const styles={preparing:['0111010001101011000101110','#64d2ff','PREPARING'],running:['1000011000111001100010000','#5de6a0','WORKING'],waitingForApproval:['0010000100001000000000100','#ffb84d','APPROVAL'],waitingForInput:['0111010001001100000000100','#be96ff','QUESTION'],reconnecting:['0111010000000011000101110','#64d2ff','RECONNECTING'],completed:['0000100010001001010001000','#5de6a0','COMPLETED'],idle:['0101001010010100101001010','#85828e','IDLE'],cancelled:['1000101010001000101010001','#85828e','CANCELLED'],timedOut:['1111110001010100010011111','#ffb84d','TIMED OUT'],failed:['1000101010001000101010001','#ff6961','FAILED'],disconnected:['1100000100001001000011000','#ff6961','OFFLINE']};
        function api(p){return bridge+p+(p.includes('?')?'&':'?')+'token='+encodeURIComponent(token)}async function go(p){try{return (await fetch(api(p),{cache:'no-store'})).ok}catch{return false}}function openQuota(){if(window.dashboard?.navigationEnabled)go('/open/quota')}function openThread(id){if(window.dashboard?.navigationEnabled)go('/open/thread?id='+encodeURIComponent(id))}function age(ts){let s=Math.max(0,Date.now()/1000-ts),v;if(s<60)return'now';if(s<3600)v=Math.floor(s/60)+'m';else if(s<86400)v=Math.floor(s/3600)+'h';else if(s<604800)v=Math.floor(s/86400)+'d';else if(s<2592000)v=Math.floor(s/604800)+'w';else if(s<31536000)v=Math.floor(s/2592000)+'mo';else v=Math.floor(s/31536000)+'y';return v+' ago'}function reset(ts){if(!Number.isFinite(ts))return '';let s=ts-Date.now()/1000;if(s>0&&s<86400){let h=Math.floor(s/3600),m=Math.floor((s%3600)/60);return'↻ '+(h?h+'h ':'')+m+'m'}return'↻ '+new Date(ts*1000).toLocaleDateString(undefined,{weekday:'short',hour:'2-digit',minute:'2-digit'})}function niceModel(x){return(x||'Codex').replace(/^gpt-/,'').replaceAll('-',' ')}
        function icon(state){let s=styles[state]||styles.idle,el=document.createElement('span');el.className='state';el.style.color=s[1];[...s[0]].forEach(x=>{let i=document.createElement('i');if(x==='1')i.className='on';el.append(i)});return el}function meta(t){let m=niceModel(t.model),e=t.effort?(' · '+t.effort):'',v=Number.isFinite(t.speed)?(' · '+t.speed.toFixed(1)+' tok/s'):'';return m+e+v}
        function quotaHTML(q){return q?'<span class="quota"><label>'+q.label.toUpperCase()+'</label><b>'+Math.round(q.remaining)+'%</b><time>'+reset(q.resetsAt)+'</time></span>':''}
        function renderTop(d) {
            const quotas = document.getElementById('quotas')
            const html = quotaHTML(d.quota?.primary) + quotaHTML(d.quota?.secondary)
            const next = html || '<span class="quota"><label>QUOTA UNAVAILABLE</label></span>'
            if (quotas.innerHTML !== next) quotas.innerHTML = next
            const fresh = document.getElementById('fresh')
            fresh.dataset.stale = String(!!d.staleQuota)
            fresh.textContent = d.staleQuota ? 'LAST SYNC ' + age(d.refreshedAt)
                : Number.isFinite(d.refreshedAt) ? 'SYNC ' + age(d.refreshedAt) : 'WAITING FOR SYNC'
            for (const box of document.querySelectorAll('[data-option]')) {
                if (!box.disabled && d.display) box.checked = !!d.display[box.dataset.option]
            }
        }
        async function setDisplayOption(box) {
            const checked = box.checked
            box.disabled = true
            try {
                const response = await fetch(api('/settings/display?option=' + box.dataset.option + '&value=' + checked))
                if (!response.ok) throw new Error('Setting was not applied')
                const values = await response.json()
                box.checked = !!values[box.dataset.option]
                await refresh()
            } catch { box.checked = !checked }
            finally { box.disabled = false }
        }
        function lineage(card, t) {
            if (!t.parentID) return
            card.classList.add('subtask')
            const label = document.createElement('div')
            label.className = 'lineage'
            label.textContent = [t.role || 'Subtask', t.parentTitle].filter(Boolean).join(' · ')
            card.append(label)
        }
        function handoff(t, label) {
            const button = document.createElement('button')
            button.className = 'handoff'
            button.textContent = label
            button.disabled = !window.dashboard?.navigationEnabled
            button.onclick = event => { event.stopPropagation(); openThread(t.id) }
            return button
        }
        function cardStructure(t){return JSON.stringify([t.id,t.state,t.title,t.model,t.effort,t.parentID,t.parentTitle,t.role,t.plan||[],t.question||null])}function activeCard(t){let s=styles[t.state]||styles.idle,c=document.createElement('article');c.className='card working';c.dataset.id=t.id;c.dataset.structure=cardStructure(t);c.style.setProperty('--state',s[1]);let h=document.createElement('div');h.className='head';h.append(icon(t.state));let title=document.createElement('span');title.className='title';title.textContent=t.title;let chip=document.createElement('span');chip.className='chip';chip.textContent=meta(t);let a=document.createElement('span');a.className='age';a.textContent=age(t.updatedAt);h.append(title,chip,a);h.onclick=()=>openThread(t.id);c.append(h);lineage(c,t);let act=document.createElement('div');act.className='activity';act.innerHTML='<span class="spark">✦</span><span></span>';act.lastChild.textContent=t.thinking||t.message||s[2];c.append(act);if(t.plan?.length){let tasks=document.createElement('div');tasks.className='tasks';tasks.innerHTML='<h4>TASKS · '+t.plan.filter(x=>x.status==='completed').length+'/'+t.plan.length+'</h4>';let active=t.plan.filter(x=>x.status==='in_progress'||x.status==='inProgress'),pending=t.plan.filter(x=>x.status!=='completed'&&!active.includes(x)),done=t.plan.filter(x=>x.status==='completed'),visible=t.plan.length<=4?t.plan:[...active,...pending,...done.slice(-3)].slice(0,4);visible.forEach(x=>{let r=document.createElement('div');r.className='task '+(x.status==='completed'?'done':'');r.innerHTML='<i>'+(x.status==='completed'?'✓':x.status==='in_progress'||x.status==='inProgress'?'▸':'·')+'</i><span></span>';r.lastChild.textContent=x.text;tasks.append(r)});c.append(tasks)}if(t.question){let q=document.createElement('div');q.className='question';let b=document.createElement('b');b.textContent=t.question.title||'QUESTION';let p=document.createElement('p');p.textContent=t.question.text;let opts=document.createElement('div');opts.className='options';(t.question.options||[]).forEach(o=>{let x=document.createElement('button');x.className='option';x.textContent='Copy: '+o.label;x.disabled=!window.dashboard?.navigationEnabled;x.title='Copy this option and open the conversation';x.onclick=e=>answer(e,t.id,o.label);opts.append(x)});q.append(b,p,handoff(t,'Open in Codex to answer'),opts);c.append(q)}
        else if(t.state==='waitingForApproval')c.append(handoff(t,'Review in Codex'))
        return c}
        function sessionDetail(t){let s=styles[t.state]||styles.idle,c=document.createElement('button');c.className='card complete sessionDetail';c.thread=t;c.style.setProperty('--state',s[1]);c.onclick=()=>openThread(t.id);let h=document.createElement('div');h.className='head';h.append(icon(t.state));let title=document.createElement('span');title.className='title';title.textContent=t.title;let chip=document.createElement('span');chip.className='chip';chip.textContent=meta(t);let a=document.createElement('span');a.className='age';a.textContent=new Date(t.updatedAt*1000).toLocaleString();h.append(title,chip,a);let r=document.createElement('div');r.className='result';r.textContent=t.message||t.thinking||s[2];let hint=document.createElement('div');hint.className='openHint';hint.textContent='CLICK AGAIN · OPEN →';c.append(h,r,hint);lineage(c,t);return c}
        function expandSession(t,b){let open=body.querySelector('#history .sessionDetail');if(open?.thread)open.replaceWith(sessionRow(open.thread));expandedSessionID=t.id;let d=sessionDetail(t);b.replaceWith(d);d.animate([{height:'42px',opacity:.4},{height:'84px',opacity:1}],{duration:500,easing:'ease-out'})}
        function sessionRow(t){let s=styles[t.state]||styles.idle,b=document.createElement('button');b.className='session';b.style.setProperty('--status',s[1]);b.onclick=()=>expandSession(t,b);b.append(icon(t.state));let c=document.createElement('span');c.className='copy';let title=document.createElement('b');title.textContent=t.title;let small=document.createElement('small');let st=document.createElement('em');st.textContent=s[2];let mm=document.createElement('span');mm.textContent=[t.parentID?(t.role||'Subtask'):null,meta(t)].filter(Boolean).join(' · ');small.append(st,mm);c.append(title,small);let when=document.createElement('span');when.className='age speed';when.textContent=age(t.updatedAt);b.append(c,when);return b}
        function session(t){return expandedSessionID===t.id?sessionDetail(t):sessionRow(t)}
        function historyShell(active,count){let f=document.createDocumentFragment();if(active){let t=document.createElement('button');t.className='historyToggle';t.innerHTML='<span class="arrow">'+(historyOpen?'▾':'▸')+'</span><span>HISTORY</span><span class="count">'+count+'</span>';t.onclick=()=>{historyOpen=!historyOpen;renderMode(window.dashboard)};f.append(t)}let h=document.createElement('div');h.id='history';h.className='history '+(!active||historyOpen?'open':'');let l=document.createElement('div');l.id='loader';l.className='loader';l.textContent='LOADING…';h.append(l);f.append(h);return f}
        async function loadMore() {
            const history = document.getElementById('history'), loader = document.getElementById('loader')
            if (!history || loading || shown >= total) return
            loading = true
            loader.classList.add('on')
            try {
                const page = await (await fetch(api('/sessions?offset=' + shown + '&limit=5'))).json()
                if (!history.isConnected) return
                for (const row of page.items) history.insertBefore(session(row),loader)
                shown += page.items.length
                total = page.total
            } catch {} finally {
                if (history.isConnected) { loader.classList.remove('on'); loading = false }
            }
        }
        function renderMode(d){window.dashboard=d;let active=d.active?.length>0,mode=active?'active':'idle',scroll=body.scrollTop,cid=d.completion?.id||null;if(cid&&cid!==lastCompletionID)expandedSessionID=cid;if(!cid&&expandedSessionID===lastCompletionID)expandedSessionID=null;lastCompletionID=cid;body.innerHTML='';loading=false;if(d.failure)body.append(sessionDetail(d.failure));if(d.completion)body.append(session(d.completion));(d.active||[]).forEach(t=>body.append(activeCard(t)));body.append(historyShell(active,d.threadCount));shown=0;total=d.threadCount;if(!active||historyOpen)loadMore();if(mode===lastMode)body.scrollTop=scroll;lastMode=mode}
        function layoutFingerprint(d){return JSON.stringify([(d.active||[]).map(cardStructure),d.completion?cardStructure(d.completion):null,d.failure?cardStructure(d.failure):null,d.display?.showSpeed,d.threadCount])}function patchLive(d){let cards=[...body.querySelectorAll('.card.working')];if(cards.length!==(d.active||[]).length)return false;for(let i=0;i<cards.length;i++){let t=d.active[i],c=cards[i];if(c.dataset.id!==t.id||c.dataset.structure!==cardStructure(t))return false;const chip=c.querySelector('.head .chip');if(chip&&chip.textContent!==meta(t))chip.textContent=meta(t);let a=c.querySelector('.head .age'),v=age(t.updatedAt);if(a&&a.textContent!==v)a.textContent=v;let x=c.querySelector('.activity span:last-child'),s=styles[t.state]||styles.idle,m=t.thinking||t.message||s[2];if(x&&x.textContent!==m)x.textContent=m}return true}
        let fetching = false, refreshTimer = null
        async function refresh() {
            if (fetching) return
            fetching = true
            try {
                const d = await (await fetch(api('/dashboard'),{cache:'no-store'})).json()
                renderTop(d)
                const fingerprint = layoutFingerprint(d)
                if (fingerprint !== window.fp || !patchLive(d)) {
                    window.fp = fingerprint
                    renderMode(d)
                } else window.dashboard = d
            } catch {} finally { fetching = false }
        }
        function followVisibility() {
            clearInterval(refreshTimer)
            if (!document.hidden) {
                refresh()
                refreshTimer = setInterval(refresh,1500)
            }
        }
        document.addEventListener('visibilitychange',followVisibility)
        followVisibility()
        if (document.hidden) refresh()
        body.addEventListener('scroll',()=>{let h=document.getElementById('history');if(h&&h.classList.contains('open')&&body.scrollTop+body.clientHeight>=body.scrollHeight-10)loadMore()},{passive:true});body.addEventListener('wheel', event => {
            if (body.scrollHeight > body.clientHeight && Math.abs(event.deltaY) > Math.abs(event.deltaX)) event.stopPropagation()
        }, {passive:true});
        async function answer(e,id,value){e.stopPropagation();if(!window.dashboard?.navigationEnabled||!await go('/answer?thread='+encodeURIComponent(id)+'&value='+encodeURIComponent(value)))return;let t=document.getElementById('toast');t.classList.add('on');setTimeout(()=>t.classList.remove('on'),1800)}function togglePalette(e){e.stopPropagation();document.getElementById('palette').classList.toggle('open')}function setAccent(e,n){e.stopPropagation();document.documentElement.dataset.accent=n;document.querySelectorAll('.swatch').forEach(x=>x.classList.toggle('active',x.dataset.name===n));go('/settings/accent?value='+n)}function setFont(e,n,v){e.stopPropagation();document.documentElement.style.setProperty('--scale',v);document.querySelectorAll('.font').forEach(x=>x.classList.toggle('active',x.dataset.name===n));go('/settings/font?value='+n)}
        </script></body></html>
        """
    }

    private func updateActionAlert(_ snapshot: CodexDashboardSnapshot) async {
        guard let thread = snapshot.threads.first(where: { snapshot.activity(for: $0).needsUserAction }) else {
            if actionAlertKey != nil { try? await rpc.dismiss(activityID: Self.actionActivityID); actionAlertKey = nil }
            return
        }
        let activity = snapshot.activity(for: thread)
        let question = snapshot.details(for: thread)?.question?.question
        let preview = preferences.isEnabled(.expandWhenNeeded)
        let key = "\(thread.id):\(activity.rawValue):\(question ?? ""):\(preview)"
        guard key != actionAlertKey else { return }
        let isQuestion = activity == .waitingForInput
        let descriptor = AtollLiveActivityDescriptor(
            id: Self.actionActivityID,
            bundleIdentifier: AtollRPCClient.bundleIdentifier,
            priority: .high,
            title: isQuestion ? "Codex has a question" : "Codex needs approval",
            subtitle: trim(question ?? thread.displayName, length: 54),
            leadingIcon: .symbol(name: isQuestion ? "questionmark.bubble.fill" : "hand.raised.fill", size: 17),
            trailingContent: .icon(.symbol(name: "arrow.up.right", size: 13)),
            accentColor: isQuestion ? .purple : .orange,
            badgeIcon: badge,
            allowsMusicCoexistence: true,
            metadata: ["threadID": thread.id, "activity": activity.rawValue],
            sneakPeekConfig: AtollSneakPeekConfig(enabled: preview, duration: 6, style: .standard, showOnUpdate: preview),
            sneakPeekTitle: isQuestion ? "Codex has a question" : "Approval required",
            sneakPeekSubtitle: trim(question ?? thread.displayName, length: 54)
        )
        if await publishActivity(descriptor) { actionAlertKey = key }
    }

    private func publishActivity(_ descriptor: AtollLiveActivityDescriptor) async -> Bool {
        do {
            do { try await rpc.update(descriptor) } catch { try await rpc.present(descriptor) }
            return true
        } catch { return false }
    }

    private func updateOutcomeAlert(_ snapshot: CodexDashboardSnapshot) async {
        let failure = snapshot.threads.filter { snapshot.isRecentFailure($0) }.max {
            failureTime($0, in: snapshot) < failureTime($1, in: snapshot)
        }
        let completion = recentCompletion(in: snapshot)
        let completedAt = completion.flatMap { snapshot.details(for: $0)?.turnCompletedAt }
        let failed = failure.map { failureTime($0, in: snapshot) >= (completedAt ?? .distantPast) } ?? false
        guard let thread = failed ? failure : completion else {
            if let id = activeOutcomeID { try? await rpc.dismiss(activityID: id) }
            activeOutcomeID = nil
            return
        }
        let eventTime = failed ? failureTime(thread, in: snapshot) : completedAt ?? .distantPast
        let key = "\(thread.id):\(failed):\(eventTime.timeIntervalSince1970)"
        guard key != outcomeKey else { return }
        let id = failed ? failureActivityID : Self.completionActivityID
        if let previous = activeOutcomeID, previous != id { try? await rpc.dismiss(activityID: previous) }
        let title = failed ? "Codex turn failed" : "Codex task completed"
        let subtitle = trim(snapshot.details(for: thread)?.latestMessage ?? thread.displayName, length: 54)
        let descriptor = AtollLiveActivityDescriptor(
            id: id, bundleIdentifier: AtollRPCClient.bundleIdentifier, priority: .high,
            title: title, subtitle: subtitle,
            leadingIcon: .symbol(name: failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill", size: 17),
            trailingContent: .icon(.symbol(name: "arrow.up.right", size: 13)),
            accentColor: failed ? .red : .green, badgeIcon: badge, allowsMusicCoexistence: true,
            metadata: ["threadID": thread.id, "activity": failed ? "failed" : "completed"],
            sneakPeekConfig: AtollSneakPeekConfig(enabled: true, duration: 6, style: .standard, showOnUpdate: true),
            sneakPeekTitle: title, sneakPeekSubtitle: subtitle
        )
        if await publishActivity(descriptor) {
            activeOutcomeID = id
            outcomeKey = key
            if failed && preferences.isEnabled(.errorSound) && eventTime >= canSoundAfter {
                NSSound(named: NSSound.Name("Basso"))?.play()
            }
        }
    }

    private func failureTime(_ thread: CodexThreadSummary, in snapshot: CodexDashboardSnapshot) -> Date {
        snapshot.details(for: thread)?.turnFailedAt ?? Date(timeIntervalSince1970: TimeInterval(thread.updatedAt))
    }

    private func recentCompletion(in snapshot: CodexDashboardSnapshot) -> CodexThreadSummary? {
        snapshot.threads.first { snapshot.isRecentCompletion($0, within: 30) }
    }

    private func metadata(for snapshot: CodexDashboardSnapshot) -> [String: String] {
        var values = ["provider": "codex", "schemaVersion": "4", "companionVersion": CodexQuotaAtollApp.releaseVersion]
        if let thread = recentCompletion(in: snapshot), let date = snapshot.details(for: thread)?.turnCompletedAt {
            values["autoOpenEvent"] = "\(thread.id):\(Int64(date.timeIntervalSince1970))"
        }
        return values
    }

    private func displayOptionsHTML() -> String {
        CodexDisplayOption.allCases.map { option in
            let checked = preferences.isEnabled(option) ? "checked" : ""
            return #"<label><input type="checkbox" data-option="\#(option.rawValue)" \#(checked) onchange="setDisplayOption(this)">\#(option.label)</label>"#
        }.joined()
    }

    private func paletteHTML(active: CodexAccentTheme) -> String {
        CodexAccentTheme.allCases.map { theme in
            let selected = theme == active ? " active" : ""
            return #"<button class="swatch\#(selected)" data-name="\#(theme.rawValue)" style="background:\#(theme.cssColor)" onclick="setAccent(event,'\#(theme.rawValue)')" aria-label="\#(theme.rawValue) accent"></button>"#
        }.joined()
    }

    private func fontPaletteHTML(active: CodexDashboardTextSize) -> String {
        CodexDashboardTextSize.allCases.map { size in
            let selected = size == active ? " active" : ""
            return #"<button class="font\#(selected)" data-name="\#(size.rawValue)" onclick="setFont(event,'\#(size.rawValue)',\#(size.cssScale))">\#(size.label)</button>"#
        }.joined()
    }

    private func codexIcon() -> AtollIconDescriptor {
        for path in [
            "/Applications/ChatGPT.app/Contents/Resources/icon-codex-dark-color.png",
            "/Applications/ChatGPT.app/Contents/Resources/icon-codex-light.png",
        ] {
            if let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
                return .image(data: data, size: CGSize(width: 32, height: 32), cornerRadius: 7)
            }
        }
        return .symbol(name: "circle.hexagongrid.fill", size: 24, weight: .semibold)
    }

    private func color(for remaining: Double) -> AtollColorDescriptor {
        switch remaining { case ...10: return .red; case ...25: return .orange; default: return preferences.accentTheme.atollColor }
    }

    private func trim(_ string: String, length: Int) -> String {
        string.count <= length ? string : String(string.prefix(length - 1)) + "…"
    }
}
