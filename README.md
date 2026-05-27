# Linux Password Manager
## Command Line Tool

### About
This tool aims to provide a secure password/credential storage mechanism for Linux users. It uses industry standard encryption provided by GNU GPG (GnuPG). There are two version of the script included in the repository:

- `password_manager.sh` - requires the [bash-tools](https://github.com/MattChiswell/bash-tools) library.
- `password_manager_standalone.sh` - has no external dependencies other than GnuPG.

This project was developed independently before I became aware of [pass](https://www.passwordstore.org/), a similar Unix password manager using GPG. After discovering pass, I chose to continue development because my implementation and workflow differ in several ways. Users interested in the original project can find the source code [here](https://git.zx2c4.com/password-store/).

### Installation
There is no installer for this script. If you are not using the standalone version, as mentioned above, [bash-tools](https://github.com/MattChiswell/bash-tools) is required and you will need to adjust the path to match the location of the library. The script also requires both `GnuPG` and `getopt`.

### Usage
This tool assumes the existence of a valid GPG ID and will not assist in the creation of a new key.

This tool will create its own directory under the users home, this directory (`.pm-keychain`) is the root keychain. Typically, no password files will be stored directly under this directory. When using the `init` command, if no `--path` is specified, a `default` keychain directory will be created at `~/.pm-keychain/default/`, this will be where all password files are stored if a specific keychain directory is not given.

Below is an example workflow, initialising a new default keychain, adding a new password file to it and also creating a custom keychain directory and assigning a password file there as well:

- `./password_manager.sh init ABCDEFG1234567` - initialise a new keychain with GPG-ID 'ABCDEFG1234567', creates '~/.pm-keychain/default/'
- `./password_manager.sh add a-password-file` - add 'a-password-file' to the default keychain, it will be encrypted with the GPG-ID that was used to create the keychain
- `./password_manager.sh init --path=web ABCDEFG1234567` - initialise a new keychain with GPG-ID 'ABCDEFG1234567', creates '~/.pm-keychain/web/'
- `./password_manager.sh add web/some-password-file` - add 'some-password-file' to 'web'

### Supported Commands
- `add [-p,--print] [-g,--generate] [-f,--force] password-name` - add a new password
- `del [-r,--recursive] [-f,--force] password-name|keychain-name` - delete a password file or entire keychain directory
- `edit password-name` - edit a password file in a text editor (editor can be set to nano for example by passing `EDITOR=nano` like `EDITOR=nano ./password_manager.sh edit password-name`)
- `gen [-l,--length=[num]] [-n,--no-symbols] [-p,--plain]` - generate a random password with options and display it
- `init [-p,--path=[dir]] gpg-id` - initialise a new keychain with given gpg-id
- `list keychain-name` - list all password files or password-files inside given keychain
- `show [-p,--plain] password-name` - show the contents of the given password-name
- `help` - show detailed help text
- `version` - show version number

### Related Projects

This project was developed independently, but users familiar with the Unix password manager ecosystem may notice conceptual similarities to [pass](https://www.passwordstore.org/), which also uses GPG and shell tooling to manage encrypted password stores.

`pass` helped popularise the “Unix password manager” approach and is worth exploring for users interested in similar tools. That implementation has many more advanced features like `git` integration and web browser plugins.
