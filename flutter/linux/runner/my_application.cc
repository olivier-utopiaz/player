// Player's window on Linux (kept in the repository; "flutter create" does not replace it).
#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  FlMethodChannel* window_channel;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// A "setSize" call from Dart (lib/desktop_window.dart), applied by apply_size.
struct SizeRequest {
  GtkWidget* view;
  FlMethodCall* call;
  int min_width, min_height;
  int width, height;  // 0 = keep the current size.
  gboolean locked;    // The user cannot resize the window.
};

// Integer argument of a method call, or 0 if it is missing.
static int int_arg(FlValue* args, const gchar* name) {
  FlValue* value = fl_value_lookup_string(args, name);
  return value != nullptr && fl_value_get_type(value) == FL_VALUE_TYPE_INT
             ? static_cast<int>(fl_value_get_int(value))
             : 0;
}

static gboolean apply_size(gpointer user_data) {
  SizeRequest* request = static_cast<SizeRequest*>(user_data);
  GtkWidget* toplevel = gtk_widget_get_toplevel(request->view);
  if (GTK_IS_WINDOW(toplevel)) {  // Not while the window is closing.
    GtkWindow* window = GTK_WINDOW(toplevel);
    // The minimum is set on the content: GTK adds the shadow and the title bar, which GNOME windows
    // draw themselves. Limits set on the window would include them.
    gtk_widget_set_size_request(request->view, request->min_width,
                                request->min_height);
    // Locked: the largest size is the smallest one too (-1 = the size requested by the content; GTK
    // raises a maximum of 0 to it). gtk_window_set_resizable(FALSE) could give the big size back.
    GdkGeometry geometry = {};
    geometry.min_width = geometry.min_height = -1;
    gtk_window_set_geometry_hints(
        window, nullptr, &geometry,
        static_cast<GdkWindowHints>(
            request->locked ? GDK_HINT_MIN_SIZE | GDK_HINT_MAX_SIZE : 0));
    if (request->width > 0 && request->height > 0)
      gtk_window_resize(window, request->width, request->height);
  }
  fl_method_call_respond_success(request->call, nullptr, nullptr);
  g_object_unref(request->call);
  g_object_unref(request->view);
  g_free(request);
  return G_SOURCE_REMOVE;
}

static void window_method_cb(FlMethodChannel* channel, FlMethodCall* call,
                             gpointer user_data) {
  FlValue* args = fl_method_call_get_args(call);
  if (g_strcmp0(fl_method_call_get_name(call), "setSize") != 0 ||
      fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  SizeRequest* request = g_new0(SizeRequest, 1);
  request->view = GTK_WIDGET(g_object_ref(user_data));
  request->call = FL_METHOD_CALL(g_object_ref(call));
  request->min_width = int_arg(args, "minWidth");
  request->min_height = int_arg(args, "minHeight");
  request->width = int_arg(args, "width");
  request->height = int_arg(args, "height");
  FlValue* locked = fl_value_lookup_string(args, "locked");
  request->locked = locked != nullptr &&
                    fl_value_get_type(locked) == FL_VALUE_TYPE_BOOL &&
                    fl_value_get_bool(locked);
  // Flutter also runs Dart's calls while GTK is laying out the window (it waits there for a frame of
  // the new size). GTK forgets a resize asked for at that moment: do it once the layout is over.
  g_idle_add_full(G_PRIORITY_HIGH_IDLE, apply_size, request, nullptr);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Integrated title bar (GNOME, Zorin, Ubuntu); elsewhere (Mint, KDE…),
  // the window manager's usual title bar.
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) use_header_bar = FALSE;
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "Player");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "Player");
  }

  // Comfortable size on first launch. The minimum size is set from Dart (lib/desktop_window.dart):
  // a GTK minimum here would stop the mini player from shrinking the window.
  gtk_window_set_default_size(window, 1180, 800);
  // Same name as the app ID: this is how the packages (Flatpak, Snap, .deb) install the icon.
  gtk_window_set_icon_name(window, "net.utopiaz.player");

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#ECEEF3");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->window_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "net.utopiaz.player/window", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->window_channel,
                                            window_method_cb, view, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->window_channel);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
