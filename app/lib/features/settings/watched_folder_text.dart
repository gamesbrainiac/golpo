// Every word the Watched folder section of Settings shows or announces, in
// one place (add-library task 2.18).

/// The section heading.
const watchedFolderHeading = 'Watched folder';

/// What the section is for.
const watchedFolderExplanation =
    'Golpo adds audio files you put in this folder to your library.';

/// Shown while no folder is chosen.
const watchedFolderNoneChosen = 'No folder chosen';

/// The action that opens the system folder picker for the first time.
const watchedFolderChoose = 'Choose a folder';

/// The action that picks another folder.
const watchedFolderChange = 'Change folder';

/// The action that stops watching the folder.
const watchedFolderRemove = 'Remove folder';

/// Shown when the system no longer lets Golpo read the chosen folder.
const watchedFolderRevoked =
    'Golpo can no longer open this folder, so nothing is imported from it.';

/// The action that picks a folder after access was lost.
const watchedFolderChooseAgain = 'Choose a folder again';

/// Shown when the system folder picker could not give Golpo lasting access.
const watchedFolderPickFailed =
    'Golpo could not keep access to that folder. Try choosing it again.';

/// What a screen reader says for the folder row.
String watchedFolderSpoken(String? name, {required bool revoked}) {
  if (name == null) return 'Watched folder: none chosen';
  if (revoked) return 'Watched folder: $name. $watchedFolderRevoked';
  return 'Watched folder: $name';
}
