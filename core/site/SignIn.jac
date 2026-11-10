"""Sign in or create an account. Watches and alerts are private to each account."""
import from "@jac/runtime" { useNavigate, jacLogin, jacSignup, jacIsLoggedIn, Navigate, SignupResult }
import from core.api { me }

def:pub SignIn -> JsxElement {
    nav = useNavigate();
    has mode: str = "signup",
        email: str = "",
        password: str = "",
        busy: bool = False,
        error: str = "";

    async def submit {
        ok: bool = False;
        made: SignupResult | None = None;
        if not email.strip() or not password {
            error = "Enter an email and a password.";
            return;
        }
        busy = True;
        error = "";
        try {
            if mode == "signup" {
                made = await jacSignup(email.strip(), password);
                if not made.success {
                    error = made.error or "Could not create the account.";
                    busy = False;
                    return;
                }
            }
            ok = await jacLogin(email.strip(), password);
            if ok {
                await me(email.strip());
            }
        } except Exception as e {
            error = "The server did not answer: " + str(e);
        }
        busy = False;
        if ok {
            nav("/watches" if mode == "signup" else "/", {"replace": True});
        } elif not error {
            error = "Wrong email or password.";
        }
    }

    if jacIsLoggedIn() {
        return <Navigate to="/" replace={True}/>;
    }
    <div className="flex min-h-svh items-center justify-center bg-slate-50 p-4">
        <div className="w-full max-w-sm">
            <div className="mb-6 text-center">
                <div className="text-2xl font-semibold tracking-tight">ClearHorizon</div>
                <p className="mt-1 text-sm text-slate-500">Alerts when Peruvian budgets and rules change the programs you depend on.</p>
            </div>
            <div className="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
                <h1 className="text-lg font-semibold">{"Create your account" if mode == "signup" else "Sign in"}</h1>
                <form
                    className="mt-4 space-y-3"
                    onSubmit={lambda (e: any) {
                        e.preventDefault();
                        submit();
                    }}
                >
                    <label className="block text-xs font-medium text-slate-600">
                        Email
                        <input
                            name="email"
                            type="email"
                            autoComplete="email"
                            value={email}
                            onChange={lambda (e: any) { email = e.target.value; }}
                            className="mt-1 h-10 w-full rounded-lg border border-slate-300 px-3 text-sm outline-none focus:ring-2 focus:ring-teal-400"
                        />
                    </label>
                    <label className="block text-xs font-medium text-slate-600">
                        Password (8+ characters)
                        <input
                            name="password"
                            type="password"
                            autoComplete={"new-password" if mode == "signup" else "current-password"}
                            value={password}
                            onChange={lambda (e: any) { password = e.target.value; }}
                            className="mt-1 h-10 w-full rounded-lg border border-slate-300 px-3 text-sm outline-none focus:ring-2 focus:ring-teal-400"
                        />
                    </label>
                    {error and <p className="text-sm text-red-600" role="alert">{error}</p>}
                    <button
                        type="submit"
                        disabled={busy}
                        className="h-10 w-full rounded-lg bg-teal-600 text-sm font-medium text-white hover:bg-teal-700 disabled:opacity-60"
                    >
                        {("Working…" if busy else ("Create account" if mode == "signup" else "Sign in"))}
                    </button>
                </form>
                <button
                    className="mt-4 text-sm text-teal-700 hover:underline"
                    onClick={lambda { mode = "signin" if mode == "signup" else "signup"; error = ""; }}
                >
                    {"I already have an account" if mode == "signup" else "Create a new account"}
                </button>
            </div>
        </div>
    </div>
}
