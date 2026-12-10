//! Quest: e/2
//! Started: 2026-12-11
//!
//! ╔═[ QUEST ]════════════════════════════════════════════════════════════════╗
//! ║ #0002 Hello, Cargo                                                       ║
//! ║ E-Rank Awakened · Drill (under an hour) · 10 XP · Cargo and Tooling      ║
//! ║ id: hello-cargo                                                          ║
//! ║                                                                          ║
//! ║ Create a binary crate with cargo new, run it with cargo run, and change  ║
//! ║ the greeting to print your name. Find where the compiled binary lives    ║
//! ║ under target/.                                                           ║
//! ║                                                                          ║
//! ║ Skills: cargo new, cargo run                                             ║
//! ╚══════════════════════════════════════════════════════════════════════════╝

fn main() {
    println!("Hello, dilicalflame.");
}

#[cfg(test)]
mod tests {
    #[test]
    fn it_works() {
        assert_eq!(2 + 2, 4);
    }
}
