# A brace in a comment must not terminate extraction: }
example_databases = {
  "override-entry" = {
    database_name = "override_db"
    db_user       = "override_role"
    db_schema     = "override_schema"
    note          = "ignored { field }"
  }
}
