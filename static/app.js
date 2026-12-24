(function () {
  "use strict";

  const $ = (id) => document.getElementById(id);

  const state = {
    p12: null,
    provision: null,
    ipa: null,
    dylib: null,
    inspected: false,
    report: null,
    inspecting: false,
    signing: false,
    result: null,
  };

  const inspectBtn = $("inspectBtn");
  const signBtn = $("signBtn");
  const inspectLabel = inspectBtn.querySelector(".btn-label");
  const signLabel = signBtn.querySelector(".btn-label");
  const inspectSpinner = inspectBtn.querySelector(".spinner");
  const signSpinner = signBtn.querySelector(".spinner");
  const step2 = $("step2");
  const step2LockNote = $("step2-lock-note");
  const step3 = $("step3");
  const inspectError = $("inspectError");
  const signError = $("signError");
  const inspectReport = $("inspectReport");
  const reportHead = $("reportHead");
  const reportGrid = $("reportGrid");
  const udidSection = $("udidSection");
  const udidList = $("udidList");
  const udidCount = $("udidCount");
  const reportWarnings = $("reportWarnings");
  const reportBlockers = $("reportBlockers");
  const passwordInput = $("passwordInput");
  const togglePassword = $("togglePassword");
  const copyFeedback = $("copyFeedback");
  const dylibInput = $("dylibInput");
  const dylibBtn = $("dylibBtn");
  const dylibName = $("dylibName");
  const clearDylib = $("clearDylib");

  const formatBytes = (bytes) => {
    if (!Number.isFinite(bytes) || bytes <= 0) return "0 B";
    const units = ["B", "KB", "MB", "GB"];
    let value = bytes;
    let i = 0;
    while (value >= 1024 && i < units.length - 1) {
      value /= 1024;
      i += 1;
    }
    return `${value >= 10 || i === 0 ? Math.round(value) : value.toFixed(1)} ${units[i]}`;
  };

  const formatDate = (iso) => {
    if (!iso) return "—";
    const date = new Date(iso);
    if (Number.isNaN(date.getTime())) return "—";
    return date.toLocaleDateString("es-ES", { day: "2-digit", month: "short", year: "numeric" });
  };

  const setAlert = (el, message) => {
    if (message) {
      el.textContent = message;
      el.hidden = false;
    } else {
      el.textContent = "";
      el.hidden = true;
    }
  };

  const setStep = (n) => {
    document.querySelectorAll(".step").forEach((el) => {
      const step = Number(el.dataset.step);
      el.classList.toggle("is-done", step < n);
      el.classList.toggle("is-active", step === n);
    });
  };

  const updateButtons = () => {
    inspectBtn.disabled = !(state.p12 && state.provision) || state.inspecting || state.signing;
    signBtn.disabled =
      !(state.inspected && state.report && state.report.ready && state.ipa) ||
      state.inspecting ||
      state.signing;
  };

  const setLoading = (which, loading) => {
    if (which === "inspect") {
      inspectLabel.textContent = loading ? "Analizando…" : "Analizar certificado";
      inspectSpinner.hidden = !loading;
    } else {
      signLabel.textContent = loading ? "Firmando IPA…" : "Preparar y firmar IPA";
      signSpinner.hidden = !loading;
    }
    updateButtons();
  };

  const updateDrop = (drop, file, hintText) => {
    const titleEl = drop.querySelector(".drop-hint");
    const fileEl = drop.querySelector(".drop-file");
    const changeEl = drop.querySelector(".drop-change");
    if (file) {
      drop.classList.add("has-file");
      titleEl.hidden = true;
      fileEl.hidden = false;
      fileEl.textContent = `${file.name} · ${formatBytes(file.size)}`;
      changeEl.hidden = false;
    } else {
      drop.classList.remove("has-file");
      titleEl.hidden = false;
      titleEl.textContent = hintText;
      fileEl.hidden = true;
      fileEl.textContent = "";
      changeEl.hidden = true;
    }
  };

  const lockStep2 = (locked) => {
    step2.classList.toggle("is-locked", locked);
    step2LockNote.textContent = locked
      ? "Primero analiza un certificado válido para desbloquear este paso."
      : "Elige la IPA que quieres firmar y revisa las opciones.";
  };

  const resetResult = () => {
    state.result = null;
    step3.hidden = true;
    setAlert($("resultWarnings"), "");
    copyFeedback.textContent = "";
  };

  const resetInspection = () => {
    state.inspected = false;
    state.report = null;
    inspectReport.hidden = true;
    reportHead.replaceChildren();
    reportGrid.replaceChildren();
    setAlert(reportWarnings, "");
    setAlert(reportBlockers, "");
    setAlert(inspectError, "");
    lockStep2(true);
    resetResult();
    setStep(1);
    updateButtons();
  };

  const detailItem = (label, value, sub, wide) => {
    const item = document.createElement("div");
    item.className = "detail-item" + (wide ? " is-wide" : "");
    const lab = document.createElement("span");
    lab.textContent = label;
    const val = document.createElement("strong");
    val.textContent = value || "—";
    item.append(lab, val);
    if (sub) {
      const small = document.createElement("small");
      small.textContent = sub;
      item.append(small);
    }
    return item;
  };

  const renderReport = (data) => {
    const cert = data.certificate || {};
    const prov = data.provision || {};
    reportHead.replaceChildren();

    const badge = document.createElement("span");
    badge.className = "badge " + (data.ready ? "badge-good" : "badge-bad");
    badge.textContent = data.ready ? "Compatible" : "Con bloqueos";
    const headText = document.createElement("span");
    headText.textContent = data.ready
      ? "Certificado listo para firmar"
      : "Revisa los bloqueos antes de continuar";
    reportHead.append(badge, headText);

    reportGrid.replaceChildren();
    const certDays =
      typeof cert.daysLeft === "number"
        ? cert.daysLeft >= 0
          ? `${cert.daysLeft} días restantes`
          : "Vencido"
        : "";
    reportGrid.append(
      detailItem("Certificado", cert.commonName, cert.issuer),
      detailItem("Vence certificado", formatDate(cert.notAfter), certDays),
      detailItem("Perfil", prov.name, prov.uuid ? `UUID ${prov.uuid}` : ""),
      detailItem("Equipo", [prov.teamName, prov.teamId ? `(${prov.teamId})` : ""].filter(Boolean).join(" ") || "—"),
      detailItem("Vence perfil", formatDate(prov.expirationDate), typeof prov.daysLeft === "number" ? `${prov.daysLeft} días restantes` : ""),
      detailItem(
        "Tipo",
        prov.kind || "—",
        prov.apsEnvironment ? `aps-environment: ${prov.apsEnvironment}` : prov.getTaskAllow ? "get-task-allow activo" : ""
      ),
      detailItem("App ID del perfil", prov.applicationIdentifier || "No declarado", "", true),
      detailItem(
        "Dispositivos",
        prov.provisionsAllDevices ? "Todos (Enterprise)" : `${prov.deviceCount || 0} UDID`,
        prov.provisionsAllDevices ? "No requiere registrar UDID" : prov.deviceCount ? "El UDID del iPhone debe estar en la lista" : "Perfil sin dispositivos registrados"
      )
    );

    const warnings = data.warnings || [];
    const blockers = data.blockers || [];
    setAlert(reportWarnings, warnings.length ? warnings.join("\n\n") : "");
    setAlert(reportBlockers, blockers.length ? blockers.join("\n\n") : "");
    
    // Show UDIDs if available
    const devices = prov.devices || [];
    if (devices.length > 0 && !prov.provisionsAllDevices) {
      udidSection.hidden = false;
      udidCount.textContent = `${devices.length} dispositivo${devices.length !== 1 ? 's' : ''}`;
      udidList.replaceChildren();
      devices.forEach((udid) => {
        const item = document.createElement("div");
        item.className = "udid-item";
        item.textContent = udid;
        udidList.appendChild(item);
      });
    } else {
      udidSection.hidden = true;
    }
    
    inspectReport.hidden = false;

    lockStep2(!data.ready);
    if (data.ready) setStep(2);
  };

  const analyze = async () => {
    if (!state.p12 || !state.provision || state.inspecting || state.signing) return;
    setAlert(inspectError, "");
    resetResult();
    state.inspecting = true;
    setLoading("inspect", true);
    try {
      const fd = new FormData();
      fd.append("p12", state.p12);
      fd.append("provision", state.provision);
      fd.append("password", passwordInput.value || "");
      const res = await fetch("/api/inspect", { method: "POST", body: fd });
      let data = null;
      try {
        data = await res.json();
      } catch (err) {
        data = null;
      }
      if (!res.ok || !data || !data.success) {
        throw new Error((data && data.error) || `No se pudo analizar (error ${res.status}).`);
      }
      state.report = data;
      state.inspected = true;
      renderReport(data);
    } catch (err) {
      resetInspection();
      setAlert(inspectError, err && err.message ? err.message : "No se pudo analizar el certificado.");
    } finally {
      state.inspecting = false;
      setLoading("inspect", false);
    }
  };

  const renderResult = (data) => {
    const app = data.app || {};
    const title = app.title || "App";
    $("resultTitle").textContent = title;
    $("resultBundle").textContent = app.bundleId || "";
    const metaParts = [];
    if (app.version) metaParts.push(`v${app.version}${app.build ? ` (${app.build})` : ""}`);
    else if (app.build) metaParts.push(`build ${app.build}`);
    if (app.minOs) metaParts.push(`iOS ${app.minOs}+`);
    if (data.size) metaParts.push(formatBytes(data.size));
    $("resultMeta").textContent = metaParts.join(" · ");

    const img = $("resultIcon");
    const fallback = $("resultIconFallback");
    fallback.textContent = (title.trim().charAt(0) || "X").toUpperCase();
    if (data.iconUrl) {
      img.onerror = () => {
        img.hidden = true;
        fallback.hidden = false;
      };
      img.onload = () => {
        img.hidden = false;
        fallback.hidden = true;
      };
      img.src = data.iconUrl;
    } else {
      img.hidden = true;
      fallback.hidden = false;
    }

    const warnings = data.warnings || [];
    setAlert($("resultWarnings"), warnings.length ? warnings.join("\n\n") : "");
    $("installBtn").href = data.installUrl || "#";
    const download = $("downloadBtn");
    download.href = data.ipaUrl || "#";
    download.setAttribute("download", data.fileName || "app.ipa");
    $("expiresLabel").textContent = `${data.expiresInHours || 24} horas`;
    copyFeedback.textContent = "";
    step3.hidden = false;
  };

  const sign = async () => {
    if (!state.inspected || !state.report || !state.report.ready || !state.ipa) return;
    if (state.signing || state.inspecting) return;
    setAlert(signError, "");
    resetResult();
    state.signing = true;
    setLoading("sign", true);
    try {
      const fd = new FormData();
      fd.append("p12", state.p12);
      fd.append("provision", state.provision);
      fd.append("password", passwordInput.value || "");
      fd.append("ipa", state.ipa);
      fd.append("bundleId", $("bundleIdInput").value.trim());
      fd.append("bundleName", $("bundleNameInput").value.trim());
      fd.append("bundleVersion", $("bundleVersionInput").value.trim());
      fd.append("minVersion", $("minVersionInput").value.trim());
      if (state.dylib) {
        fd.append("dylib", state.dylib);
      }

      const res = await fetch("/api/sign", { method: "POST", body: fd });
      let data = null;
      try {
        data = await res.json();
      } catch (err) {
        data = null;
      }
      if (!res.ok || !data || !data.success) {
        throw new Error((data && data.error) || `No se pudo firmar (error ${res.status}).`);
      }
      state.result = data;
      renderResult(data);
      setStep(3);
      step3.scrollIntoView({ behavior: "smooth", block: "start" });
    } catch (err) {
      setAlert(signError, err && err.message ? err.message : "No se pudo firmar la IPA.");
      setStep(2);
    } finally {
      state.signing = false;
      setLoading("sign", false);
    }
  };

  const copyText = async (text) => {
    if (navigator.clipboard && window.isSecureContext) {
      await navigator.clipboard.writeText(text);
      return;
    }
    const ta = document.createElement("textarea");
    ta.value = text;
    ta.setAttribute("readonly", "");
    ta.style.position = "fixed";
    ta.style.opacity = "0";
    document.body.appendChild(ta);
    ta.select();
    const ok = document.execCommand("copy");
    ta.remove();
    if (!ok) throw new Error("copy failed");
  };

  // ----- Drop zones -----

  const wireDrop = ({ dropId, inputId, extensions, onFile, errorEl, hintText }) => {
    const drop = $(dropId);
    const input = $(inputId);

    const accept = (file) => {
      if (!file) return;
      const name = (file.name || "").toLowerCase();
      if (!extensions.some((ext) => name.endsWith(ext))) {
        setAlert(errorEl, `Archivo no válido. Usa: ${extensions.join(", ")}.`);
        return;
      }
      setAlert(errorEl, "");
      onFile(file);
      updateDrop(drop, file, hintText);
    };

    drop.addEventListener("click", () => input.click());
    drop.addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") {
        e.preventDefault();
        input.click();
      }
    });
    input.addEventListener("change", () => {
      const file = input.files && input.files[0];
      accept(file);
      input.value = "";
    });
    ["dragenter", "dragover"].forEach((evt) => {
      drop.addEventListener(evt, (e) => {
        e.preventDefault();
        drop.classList.add("is-drag");
      });
    });
    drop.addEventListener("dragleave", (e) => {
      if (!drop.contains(e.relatedTarget)) drop.classList.remove("is-drag");
    });
    drop.addEventListener("drop", (e) => {
      e.preventDefault();
      drop.classList.remove("is-drag");
      const file = e.dataTransfer && e.dataTransfer.files && e.dataTransfer.files[0];
      accept(file);
    });
  };

  wireDrop({
    dropId: "dropP12",
    inputId: "p12Input",
    extensions: [".p12", ".pfx"],
    errorEl: inspectError,
    hintText: "Toca o arrastra tu .p12 o .pfx",
    onFile: (file) => {
      state.p12 = file;
      resetInspection();
    },
  });

  wireDrop({
    dropId: "dropProfile",
    inputId: "profileInput",
    extensions: [".mobileprovision"],
    errorEl: inspectError,
    hintText: "Toca o arrastra tu .mobileprovision",
    onFile: (file) => {
      state.provision = file;
      resetInspection();
    },
  });

  wireDrop({
    dropId: "dropIpa",
    inputId: "ipaInput",
    extensions: [".ipa"],
    errorEl: signError,
    hintText: "Toca o arrastra la IPA que quieres firmar",
    onFile: (file) => {
      state.ipa = file;
      setAlert(signError, "");
      if (state.result) {
        resetResult();
        if (state.inspected && state.report && state.report.ready) setStep(2);
      }
      updateButtons();
    },
  });

  passwordInput.addEventListener("input", () => {
    if (state.inspected) resetInspection();
  });

  togglePassword.addEventListener("click", () => {
    const show = passwordInput.type === "password";
    passwordInput.type = show ? "text" : "password";
    togglePassword.textContent = show ? "Ocultar" : "Mostrar";
    togglePassword.setAttribute("aria-pressed", String(show));
    togglePassword.setAttribute("aria-label", show ? "Ocultar contraseña" : "Mostrar contraseña");
  });

  inspectBtn.addEventListener("click", analyze);
  signBtn.addEventListener("click", sign);
  
  // Dylib handler
  dylibBtn.addEventListener("click", () => dylibInput.click());
  dylibInput.addEventListener("change", (e) => {
    const file = e.target.files[0];
    if (file) {
      state.dylib = file;
      dylibName.textContent = file.name;
      clearDylib.hidden = false;
    } else {
      state.dylib = null;
      dylibName.textContent = "Ninguno";
      clearDylib.hidden = true;
    }
  });
  clearDylib.addEventListener("click", () => {
    state.dylib = null;
    dylibInput.value = "";
    dylibName.textContent = "Ninguno";
    clearDylib.hidden = true;
  });

  $("copyBtn").addEventListener("click", async () => {
    if (!state.result || !state.result.installUrl) return;
    try {
      await copyText(state.result.installUrl);
      copyFeedback.textContent = "Enlace copiado. Pégalo en Safari del iPhone.";
    } catch (err) {
      copyFeedback.textContent = "No se pudo copiar. Mantén pulsado el botón de instalación para copiar el enlace.";
    }
    window.setTimeout(() => {
      if (copyFeedback.textContent) copyFeedback.textContent = "";
    }, 4500);
  });

  updateButtons();
  setStep(1);
})();
