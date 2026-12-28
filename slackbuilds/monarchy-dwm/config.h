/* MonarchyOS dwm 6.8 configuration -- Christendom heraldic tinctures.
 *
 * Palette (matches desktop/openbox/themes/Monarchy and desktop/skel/.Xresources):
 *   Sable canvas    #121110
 *   Sable surface   #181614   (bar background)
 *   Sable elevated  #211E1B   (selected tag/title background)
 *   Sable hairline  #2E2A24   (unfocused window border)
 *   Or (gold leaf)  #C6A14A   (focused window border)
 *   Or (highlight)  #DEC073   (selected tag/title foreground)
 *   Argent (vellum) #EFE9DC   (normal foreground)
 *   Scriptorium ash #9B9283   (muted text)
 *
 * See LICENSE file for copyright and license details.
 */

/* Cornerstone inscription. dwm refuses to build if Christ's name is changed
 * or removed here (the session launcher also checks it at runtime). */
#define MONARCHY_CORNERSTONE "Ave Christus Rex"
_Static_assert(__builtin_strcmp(MONARCHY_CORNERSTONE, "Ave Christus Rex") == 0,
                     "Monarchy dwm will not build without Ave Christus Rex");

/* appearance */
static const unsigned int borderpx  = 2;        /* border pixel of windows */
static const unsigned int snap      = 32;       /* snap pixel */
static const int showbar            = 1;        /* 0 means no bar */
static const int topbar             = 1;        /* 0 means bottom bar */
static const char *fonts[]          = { "Monospace:size=10:antialias=true:autohint=true" };
static const char dmenufont[]       = "Monospace:size=10:antialias=true:autohint=true";
static const char col_sable_bg[]    = "#181614";
static const char col_sable_hi[]    = "#211E1B";
static const char col_hairline[]    = "#2E2A24";
static const char col_vellum[]      = "#EFE9DC";
static const char col_gold[]        = "#C6A14A";
static const char col_gold_hi[]     = "#DEC073";
static const char *colors[][3]      = {
	/*               fg           bg            border   */
	[SchemeNorm] = { col_vellum,  col_sable_bg, col_hairline },
	[SchemeSel]  = { col_gold_hi, col_sable_hi, col_gold     },
};

/* tagging -- Roman numerals for the Christendom / Monarchy aesthetic */
static const char *tags[] = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX" };

static const Rule rules[] = {
	/* xprop(1):
	 *	WM_CLASS(STRING) = instance, class
	 *	WM_NAME(STRING) = title
	 */
	/* class      instance    title       tags mask     isfloating   monitor */
	{ "Gimp",     NULL,       NULL,       0,            1,           -1 },
};

/* layout(s) */
static const float mfact        = 0.55; /* factor of master area size [0.05..0.95] */
static const int nmaster        = 1;    /* number of clients in master area */
static const int resizehints    = 0;    /* 0 eliminates terminal edge gaps in tiled layouts */
static const int lockfullscreen = 1;    /* 1 will force focus on the fullscreen window */
static const int refreshrate    = 120;  /* refresh rate (per second) for client move/resize */

static const Layout layouts[] = {
	/* symbol     arrange function */
	{ "[=]",      tile },    /* first entry is default */
	{ "[~]",      NULL },    /* no layout function means floating behavior */
	{ "[M]",      monocle },
};

/* key definitions -- Mod4 (Super) avoids Alt clashes in terminals and editors */
#define MODKEY Mod4Mask
#define TAGKEYS(KEY,TAG) \
	{ MODKEY,                       KEY,      view,           {.ui = 1 << TAG} }, \
	{ MODKEY|ControlMask,           KEY,      toggleview,     {.ui = 1 << TAG} }, \
	{ MODKEY|ShiftMask,             KEY,      tag,            {.ui = 1 << TAG} }, \
	{ MODKEY|ControlMask|ShiftMask, KEY,      toggletag,      {.ui = 1 << TAG} },

/* helper for spawning shell commands in the pre dwm-5.0 fashion */
#define SHCMD(cmd) { .v = (const char*[]){ "/bin/sh", "-c", cmd, NULL } }

/* commands */
static char dmenumon[2] = "0"; /* component of dmenucmd, manipulated in spawn() */
static const char *dmenucmd[] = {
	"dmenu_run", "-m", dmenumon, "-fn", dmenufont,
	"-nb", col_sable_bg, "-nf", col_vellum,
	"-sb", col_sable_hi, "-sf", col_gold_hi, NULL
};
static const char *launchercmd[] = { "monarchy-launcher", NULL };
static const char *termcmd[] = {
	"/bin/sh", "-c",
	"for t in xterm urxvt st; do command -v \"$t\" >/dev/null 2>&1 && exec \"$t\"; done",
	NULL
};
static const char *handbookcmd[] = {
	"/bin/sh", "-c",
	"for t in xterm urxvt st; do command -v \"$t\" >/dev/null 2>&1 && exec \"$t\" -e monarchy-handbook; done",
	NULL
};
static const char *wallnextcmd[] = { "monarchy", "wallpaper", "next", NULL };
static const char *menucmd[]      = { "monarchy", "menu", NULL };
static const char *keyscmd[] = {
	"/bin/sh", "-c",
	"for t in xterm urxvt st; do command -v \"$t\" >/dev/null 2>&1 || continue; exec \"$t\" -title 'Monarchy keys' -e sh -c 'monarchy keys; echo; printf Enter-to-close; read -r _'; done",
	NULL
};
static const char *lockcmd[]     = { "monarchy-screensaver", NULL };

static const Key keys[] = {
	/* modifier                     key        function        argument */
	{ MODKEY,                       XK_Return, spawn,          {.v = termcmd } },
	{ MODKEY|ShiftMask,             XK_Return, zoom,           {0} },
	{ MODKEY,                       XK_d,      spawn,          {.v = dmenucmd } },
	{ MODKEY,                       XK_p,      spawn,          {.v = dmenucmd } },
	{ MODKEY|ShiftMask,             XK_d,      spawn,          {.v = launchercmd } },
	{ MODKEY,                       XK_w,      spawn,          {.v = wallnextcmd } },
	{ MODKEY|ShiftMask,             XK_h,      spawn,          {.v = handbookcmd } },
	{ MODKEY|ShiftMask,             XK_l,      spawn,          {.v = lockcmd } },
	{ MODKEY,                       XK_m,      spawn,          {.v = menucmd } },
	{ MODKEY|ShiftMask,             XK_slash,  spawn,          {.v = keyscmd } },
	{ MODKEY,                       XK_b,      togglebar,      {0} },
	{ MODKEY,                       XK_j,      focusstack,     {.i = +1 } },
	{ MODKEY,                       XK_k,      focusstack,     {.i = -1 } },
	{ MODKEY,                       XK_i,      incnmaster,     {.i = +1 } },
	{ MODKEY,                       XK_o,      incnmaster,     {.i = -1 } },
	{ MODKEY,                       XK_h,      setmfact,       {.f = -0.05} },
	{ MODKEY,                       XK_l,      setmfact,       {.f = +0.05} },
	{ MODKEY,                       XK_Tab,    view,           {0} },
	{ MODKEY,                       XK_q,      killclient,     {0} },
	{ MODKEY|ShiftMask,             XK_c,      killclient,     {0} },
	{ MODKEY,                       XK_t,      setlayout,      {.v = &layouts[0]} },
	{ MODKEY|ShiftMask,             XK_f,      setlayout,      {.v = &layouts[1]} },
	{ MODKEY,                       XK_f,      setlayout,      {.v = &layouts[2]} },
	{ MODKEY,                       XK_space,  setlayout,      {0} },
	{ MODKEY|ShiftMask,             XK_space,  togglefloating, {0} },
	{ MODKEY,                       XK_0,      view,           {.ui = ~0 } },
	{ MODKEY|ShiftMask,             XK_0,      tag,            {.ui = ~0 } },
	{ MODKEY,                       XK_comma,  focusmon,       {.i = -1 } },
	{ MODKEY,                       XK_period, focusmon,       {.i = +1 } },
	{ MODKEY|ShiftMask,             XK_comma,  tagmon,         {.i = -1 } },
	{ MODKEY|ShiftMask,             XK_period, tagmon,         {.i = +1 } },
	TAGKEYS(                        XK_1,                      0)
	TAGKEYS(                        XK_2,                      1)
	TAGKEYS(                        XK_3,                      2)
	TAGKEYS(                        XK_4,                      3)
	TAGKEYS(                        XK_5,                      4)
	TAGKEYS(                        XK_6,                      5)
	TAGKEYS(                        XK_7,                      6)
	TAGKEYS(                        XK_8,                      7)
	TAGKEYS(                        XK_9,                      8)
	{ MODKEY|ShiftMask,             XK_q,      quit,           {0} },
};

/* button definitions */
/* click can be ClkTagBar, ClkLtSymbol, ClkStatusText, ClkWinTitle, ClkClientWin, or ClkRootWin */
static const Button buttons[] = {
	/* click                event mask      button          function        argument */
	{ ClkLtSymbol,          0,              Button1,        setlayout,      {0} },
	{ ClkLtSymbol,          0,              Button3,        setlayout,      {.v = &layouts[2]} },
	{ ClkWinTitle,          0,              Button2,        zoom,           {0} },
	{ ClkStatusText,        0,              Button2,        spawn,          {.v = termcmd } },
	{ ClkClientWin,         MODKEY,         Button1,        movemouse,      {0} },
	{ ClkClientWin,         MODKEY,         Button2,        togglefloating, {0} },
	{ ClkClientWin,         MODKEY,         Button3,        resizemouse,    {0} },
	{ ClkTagBar,            0,              Button1,        view,           {0} },
	{ ClkTagBar,            0,              Button3,        toggleview,     {0} },
	{ ClkTagBar,            MODKEY,         Button1,        tag,            {0} },
	{ ClkTagBar,            MODKEY,         Button3,        toggletag,      {0} },
};
