/* SPDX-License-Identifier: GPL-2.0-or-later
 * Copyright (C) 2026 The Dodobian authors
 *
 * For test.sh: starts PROGRAM INFO detached through xfce_spawn while asking for the launcher's
 * stdout and stderr (G_SPAWN_CHILD_INHERITS_STDOUT/STDERR), a pair of flags GLib refuses together
 * with the /dev/null ones; prints one JSON line as scope-spawn.py does. Built by test.sh: the
 * introspection data gives xfce_spawn's argv as one string, so Python cannot pass these flags. */
#include <gtk/gtk.h>
#include <libxfce4ui/libxfce4ui.h>
#include <unistd.h>

static gboolean quit (gpointer loop) { g_main_loop_quit (loop); return G_SOURCE_REMOVE; }

int
main (int argc, char **argv)
{
  gchar *child[] = { argv[1], argv[2], NULL };
  GError *error = NULL;
  GMainLoop *loop;
  gboolean ok;

  gtk_init (&argc, &argv);
  ok = xfce_spawn (NULL, NULL, child, NULL,
                   G_SPAWN_CHILD_INHERITS_STDOUT | G_SPAWN_CHILD_INHERITS_STDERR,
                   FALSE, 0, NULL, FALSE, &error);
  loop = g_main_loop_new (NULL, FALSE);
  g_timeout_add (3000, quit, loop);
  g_main_loop_run (loop);
  printf ("{\"ok\": %s, \"me\": %d, \"started\": %s, \"state\": \"n/a\"}\n", ok ? "true" : "false",
          (int) getpid (), g_file_test (argv[2], G_FILE_TEST_EXISTS) ? "true" : "false");
  return 0;
}
