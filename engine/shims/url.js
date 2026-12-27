// JavaScriptCore has no URL. The validator only uses it to name the files it reads, so a path is enough.
export class URL {
  constructor(path) {
    this.path = path;
  }
}
