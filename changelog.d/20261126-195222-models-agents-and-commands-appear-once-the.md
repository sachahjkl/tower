type: Fixed

**Models, agents and commands appear once the server's plugins load**: opencode 2.4 answers before its plugins are loaded, so the lists it gives at first can be empty or partial. opencode native now reads them again when the server says they changed.
