use tauri::{ipc::CapabilityBuilder, webview::Color, Manager, WebviewUrl, WebviewWindowBuilder};

/// Adresse du casino si `CASINO_URL` n'est pas donnée à la compilation.
const ADRESSE_PAR_DEFAUT: &str = "https://casino-de-la-classe.netlify.app/";

/// L'appli ouvre le site en ligne : chaque mise à jour du site arrive
/// dans l'appli sans la réinstaller. `CASINO_URL` permet de viser le Pi.
fn adresse_casino() -> String {
    let u = option_env!("CASINO_URL")
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(ADRESSE_PAR_DEFAUT);
    if u.ends_with('/') { u.to_string() } else { format!("{u}/") }
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_notification::init())
        .setup(|app| {
            let adresse = adresse_casino();
            // le site distant n'a droit qu'aux notifications, rien d'autre
            app.add_capability(
                CapabilityBuilder::new("casino-en-ligne")
                    .remote(format!("{adresse}*"))
                    .local(false)
                    .window("main")
                    .permission("notification:default"),
            )?;

            // la page locale vérifie la connexion, puis ouvre le casino
            let fenetre = WebviewWindowBuilder::new(app, "main", WebviewUrl::App("index.html".into()))
                .initialization_script(format!("window.CASINO_URL = {adresse:?};"))
                .background_color(Color(10, 10, 11, 255));
            #[cfg(desktop)]
            let fenetre = fenetre
                .title("Casino de la classe")
                .inner_size(1360.0, 860.0)
                .min_inner_size(380.0, 600.0)
                .center();
            fenetre.build()?;
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("impossible de lancer le casino");
}
