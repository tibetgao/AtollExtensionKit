import Foundation

extension CodexInteractionServer {
    // Atoll caps inline widget HTML at 20,000 UTF-8 bytes. The dashboard loads
    // this static stylesheet through the same authenticated loopback listener.
    static let stylesheet = Data("""
        :root{color-scheme:dark;--accent:#8f7dff;--ink:#f7f6fa;--muted:#a09ca8;--dim:#66616d;--line:rgba(255,255,255,.055);--panel:rgba(10,10,13,.96)}
        :root[data-accent=lavender]{--accent:#8f7dff}
        :root[data-accent=ocean]{--accent:#55b8ff}
        :root[data-accent=mint]{--accent:#5de6a0}
        :root[data-accent=rose]{--accent:#ff79a8}
        :root[data-accent=amber]{--accent:#ffb84d}
        *{box-sizing:border-box}
        html,body{margin:0;width:100%;height:236px;overflow:hidden;background:transparent;color:var(--ink);font-family:ui-monospace,"SFMono-Regular",Menlo,monospace;font-size:calc(10px*var(--scale));-webkit-font-smoothing:antialiased}
        button{font:inherit;color:inherit}
        .shell{height:236px;background:linear-gradient(180deg,rgba(15,14,18,.98),var(--panel));overflow:hidden}
        .top{height:31px;display:flex;align-items:center;gap:12px;padding:0 9px;border-bottom:1px solid var(--line)}
        .mark{width:14px;height:14px;display:grid;grid-template-columns:repeat(5,2px);grid-auto-rows:2px;gap:1px;transform:rotate(45deg);color:var(--accent)}
        .mark i{background:currentColor}
        .mark i:nth-child(even){opacity:.25}
        .quotas{display:flex;gap:13px;min-width:0}
        .quota{display:flex;align-items:baseline;gap:5px;white-space:nowrap}
        .quota label{font-size:calc(8px*var(--scale));font-weight:800;color:var(--muted)}
        .quota b{font-size:calc(11px*var(--scale));color:var(--accent);font-variant-numeric:tabular-nums}
        .quota time{font-size:calc(7px*var(--scale));color:var(--dim)}
        .fresh{margin-left:auto;font-size:calc(7px*var(--scale));color:var(--dim);white-space:nowrap}
        .fresh:before{content:"";display:inline-block;width:4px;height:4px;margin:0 5px 1px 0;background:#5de6a0;box-shadow:0 0 5px #5de6a0}
        .gear{width:18px;height:18px;border:0;background:transparent;padding:0;cursor:pointer;color:var(--dim);font-size:13px}
        .gear:hover{color:var(--accent)}
        .body{height:205px;overflow-y:auto;overscroll-behavior:contain;padding:5px 7px 10px;scrollbar-width:none}
        .body::-webkit-scrollbar{display:none}
        .loading,.empty{height:100%;display:grid;place-items:center;color:var(--dim);font-size:calc(9px*var(--scale));letter-spacing:.08em}
        .card{position:relative;padding:7px 7px 8px;background:rgba(255,255,255,.018);margin-bottom:5px}
        .card:before{content:"";position:absolute;left:0;top:7px;bottom:7px;width:2px;background:var(--state,var(--accent))}
        .head{display:flex;align-items:center;gap:7px;min-width:0}
        .state{width:16px;height:16px;display:grid;grid-template-columns:repeat(5,2px);grid-auto-rows:2px;gap:1px;place-content:center;color:var(--state)}
        .state i{width:2px;height:2px;background:currentColor;opacity:.08}
        .state i.on{opacity:1}
        .working .state i.on{animation:blink 1s steps(2,end) infinite}
        @keyframes blink{50%{opacity:.25}
        }
        .title{flex:1;min-width:0;font-size:calc(11px*var(--scale));font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
        .chip{font-size:calc(7px*var(--scale));padding:2px 4px;background:rgba(255,255,255,.05);color:var(--muted);white-space:nowrap}
        .age{font-size:calc(7px*var(--scale));color:var(--dim);white-space:nowrap}
        .activity{display:flex;gap:7px;margin:7px 0 3px 23px;color:var(--muted);line-height:1.35;font-size:calc(9px*var(--scale))}
        .activity .spark{color:var(--accent);flex:0 0 auto}
        .activity span:last-child{display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}
        .tasks{margin:6px 0 0 23px;padding-top:5px;border-top:1px solid var(--line)}
        .tasks h4{margin:0 0 4px;font-size:calc(8px*var(--scale));color:var(--dim);letter-spacing:.06em}
        .task{display:flex;gap:6px;align-items:flex-start;min-height:16px;font-size:calc(8px*var(--scale));color:var(--muted)}
        .task i{font-style:normal;color:var(--accent)}
        .task.done{opacity:.55}
        .task.done span{text-decoration:line-through}
        .question{margin:7px 0 0 23px;padding:6px 7px;background:color-mix(in srgb,var(--accent) 10%,transparent)}
        .question b{display:block;font-size:calc(8px*var(--scale));color:var(--accent);margin-bottom:3px}
        .question p{margin:0 0 5px;font-size:calc(9px*var(--scale));line-height:1.35}
        .options{display:flex;flex-wrap:wrap;gap:4px}
        .option{border:0;background:rgba(255,255,255,.08);padding:4px 6px;cursor:pointer;font-size:calc(8px*var(--scale))}
        .option:hover{background:var(--accent);color:#0b0a0d}
        .complete{--state:#5de6a0;cursor:pointer}
        .complete .result{margin:5px 0 0 23px;color:var(--muted);font-size:calc(9px*var(--scale));white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
        .historyToggle{width:100%;height:26px;border:0;background:transparent;display:flex;align-items:center;gap:7px;padding:0 7px;color:var(--muted);cursor:pointer;font-size:calc(8px*var(--scale));border-bottom:1px solid var(--line)}
        .historyToggle:hover{color:var(--ink)}
        .historyToggle .arrow{color:var(--accent)}
        .historyToggle .count{margin-left:auto;color:var(--dim)}
        .history{display:none}
        .history.open{display:block}
        .session{width:100%;height:42px;border:0;background:transparent;display:flex;align-items:center;gap:7px;padding:3px 7px;text-align:left;cursor:pointer;border-bottom:1px solid var(--line)}
        .session:hover{background:rgba(255,255,255,.035)}
        .sessionDetail{width:100%;height:84px;overflow:hidden;border:0;text-align:left;padding-bottom:19px}
        .sessionDetail .result{white-space:normal;line-height:1.4;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical}
        .sessionDetail .openHint{position:absolute;left:30px;right:7px;bottom:5px;background:#0e0d11;color:var(--accent);font-size:calc(7px*var(--scale))}
        .copy{flex:1;min-width:0}
        .copy b{display:block;font-size:calc(10px*var(--scale));white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
        .copy small{display:flex;gap:5px;margin-top:3px;font-size:calc(7px*var(--scale));color:var(--dim)}
        .copy em{font-style:normal;color:var(--status)}
        .speed{white-space:nowrap}
        .loader{height:18px;display:none;place-items:center;color:var(--accent);font-size:8px}
        .loader.on{display:grid}
        .palette{display:none;position:absolute;z-index:9;right:7px;top:27px;padding:7px;background:#151319;box-shadow:0 8px 24px #000;gap:6px;align-items:center}
        .palette.open{display:flex}
        .swatch{width:13px;height:13px;border:0;padding:0;cursor:pointer}
        .swatch.active{outline:1px solid #fff;outline-offset:2px}
        .font{height:18px;border:0;background:rgba(255,255,255,.07);padding:0 5px;cursor:pointer;font-size:9px}
        .font.active{background:var(--accent);color:#0b0a0d}
        .toast{display:none;position:absolute;left:50%;bottom:8px;transform:translateX(-50%);background:#242029;color:#fff;padding:5px 8px;font-size:8px;z-index:12}
        .toast.on{display:block}
        .palette.open{display:grid;min-width:220px;max-height:202px;overflow:auto;border-radius:7px;color:var(--ink)}
        .palette .appearance{display:flex;align-items:center;gap:5px;padding:3px}
        .palette label{display:flex;gap:6px;align-items:center;padding:2px 3px;cursor:pointer}
        .palette input{accent-color:var(--accent)}
        .fresh[data-stale=true]:before{background:#ffb84d}
        .subtask{margin-left:12px!important;border-left:2px solid var(--accent)}
        .lineage{font-size:calc(8px*var(--scale));color:var(--muted);margin:3px 0 1px 23px}
        .handoff{border:0;background:rgba(255,255,255,.09);color:var(--ink);padding:4px 7px;cursor:pointer;font:inherit}
        """.utf8)
}
