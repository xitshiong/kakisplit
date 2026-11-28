import { useEffect, useRef, useState } from "react";

const GIS_SCRIPT_URL = "https://accounts.google.com/gsi/client";
let scriptLoad;

function loadGoogleIdentity() {
  if (window.google?.accounts?.id) return Promise.resolve(window.google.accounts.id);
  if (!scriptLoad) {
    const script = document.createElement("script");
    script.src = GIS_SCRIPT_URL;
    script.async = true;
    scriptLoad = new Promise((resolve, reject) => {
      script.onload = () => {
        const identity = window.google?.accounts?.id;
        if (identity) resolve(identity);
        else reject(new Error("Google Identity Services unavailable"));
      };
      script.onerror = reject;
      document.head.append(script);
    }).catch(error => {
      script.remove();
      scriptLoad = undefined;
      throw error;
    });
  }
  return scriptLoad;
}

const hex = bytes => Array.from(bytes, byte => byte.toString(16).padStart(2, "0")).join("");

async function createNonce() {
  const nonce = hex(crypto.getRandomValues(new Uint8Array(32)));
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(nonce));
  return { nonce, hashedNonce: hex(new Uint8Array(digest)) };
}

export default function GoogleSignInButton({ clientId, onCredential }) {
  const buttonRef = useRef(null);
  const [status, setStatus] = useState("loading");
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    const button = buttonRef.current;
    let active = true;
    let credentialReceived = false;

    async function setup() {
      try {
        const [identity, { nonce, hashedNonce }] = await Promise.all([loadGoogleIdentity(), createNonce()]);
        if (!active) return;
        identity.initialize({
          client_id: clientId,
          nonce: hashedNonce,
          callback: ({ credential }) => {
            if (!active || credentialReceived || !credential) return;
            credentialReceived = true;
            setStatus("signing-in");
            onCredential({ token: credential, nonce });
          },
        });
        identity.renderButton(button, { theme: "outline", size: "large", width: 220 });
        setStatus("ready");
      } catch {
        if (active) setStatus("error");
      }
    }

    setup();
    return () => {
      active = false;
      button.replaceChildren();
    };
  }, [clientId, onCredential, attempt]);

  return (
    <>
      <div ref={buttonRef} hidden={status === "error" || status === "signing-in"} style={{ alignSelf: "center" }} />
      {status === "loading" && <div role="status">Loading Google sign-in…</div>}
      {status === "signing-in" && <div role="status">Signing in…</div>}
      {status === "error" && (
        <>
          <div role="alert">Google sign-in couldn’t load. Please try again.</div>
          <button className="btn btn-ink" onClick={() => {
            setStatus("loading");
            setAttempt(attempt => attempt + 1);
          }}>Retry Google sign-in</button>
        </>
      )}
    </>
  );
}
