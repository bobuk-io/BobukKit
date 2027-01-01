// Text for a POSIX shell. Ting (agent prompts), Splash Finish (hook commands) and Groundwork (plans)
// each had this. To run a program there is no need for a shell: `ChildProcess` takes separate arguments.
import Foundation

public enum ShellWord {
    /// `text` as one word of sh, bash or zsh: in single quotes, a quote inside as `'\''`. Nothing in it is expanded.
    public static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
