What macOS sends an app when a click on the desktop brings it back out of Stage Manager's strip, for #3338 (2 Jan 2027).
Pushed as a throwaway branch probe/stage-desktop, run on GitHub's macOS 27 and 26, then deleted. Modes: base = only watch;
hide = take the window out at willBecomeActive and bring it back after 0.25 s, as Cra 1.0.9 does.
