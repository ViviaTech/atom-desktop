// Takes Atom's taskbar ARGS.id away for good, its widgets with it (atom/barkeep.py delete()). Prints "gone" or "none".
var p = panelById(ARGS.id), there = !!p && p.type === ARGS.container && p.screen >= 0 && p.screen < screenCount;
if (there) p.remove();
print(there ? "gone" : "none");
