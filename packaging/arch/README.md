# Arch packaging

The [candidate recipe](aur/PKGBUILD) and [.SRCINFO](aur/.SRCINFO) describe the published binary archive. They are staged here for review. This repository does not submit to the AUR automatically.

For each candidate, update the version in the Blood package, CLI, plugin and release notes. Check the archive name and guide links in the release notes. A matching prerelease tag triggers the tested build and renders PKGBUILD.in with the archive checksum. Do not substitute a checksum from a local build.

After publication, work in a fresh directory outside the checkout. Download the released PKGBUILD and SHA256SUMS. Review the recipe before running makepkg. Confirm the checksums after makepkg downloads the archive. Run `makepkg --printsrcinfo > .SRCINFO` and copy just the recipe and metadata back into this directory's aur subfolder. Test the staged CLI and user installers before proposing publication.

[Installation and rollback](../../docs/INSTALL.md) · [Omarchy proposal draft](../../docs/OMARCHY-PROPOSAL.md)
