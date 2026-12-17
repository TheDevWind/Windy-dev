// pas de console noire derrière la fenêtre sur Windows
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

fn main() {
    casino_classe_lib::run()
}
