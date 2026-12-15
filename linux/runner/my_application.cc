#include "my_application.h"

#include <cstring>
#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* main_window;
  FlMethodChannel* window_channel;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static constexpr int64_t kMinWindowDim = 160;
static constexpr int64_t kMaxWindowDim = 16384;
static constexpr int64_t kMinWindowCoord = -32768;
static constexpr int64_t kMaxWindowCoord = 32768;

// Detect the active GDK display backend rather than assuming absent
// XDG_SESSION_TYPE means X11. Only confirmed X11 sessions advertise
// absolute positioning and always-on-top.
static bool is_confirmed_x11_backend() {
  GdkDisplay* display = gdk_display_get_default();
#ifdef GDK_WINDOWING_WAYLAND
  if (display != nullptr && GDK_IS_WAYLAND_DISPLAY(display)) {
    return false;
  }
#endif
#ifdef GDK_WINDOWING_X11
  if (display != nullptr && GDK_IS_X11_DISPLAY(display)) {
    return true;
  }
#endif
  return false;
}

static const char* detect_session_type() {
  GdkDisplay* display = gdk_display_get_default();
#ifdef GDK_WINDOWING_WAYLAND
  if (display != nullptr && GDK_IS_WAYLAND_DISPLAY(display)) {
    return "wayland";
  }
#endif
#ifdef GDK_WINDOWING_X11
  if (display != nullptr && GDK_IS_X11_DISPLAY(display)) {
    return "x11";
  }
#endif
  const char* session = g_getenv("XDG_SESSION_TYPE");
  if (session != nullptr && session[0] != '\0') {
    return session;
  }
  return "unknown";
}

static bool extract_bounded_int(FlValue* map,
                                const char* key,
                                int64_t min_val,
                                int64_t max_val,
                                gint* out) {
  FlValue* val = fl_value_lookup_string(map, key);
  if (val == nullptr || fl_value_get_type(val) != FL_VALUE_TYPE_INT) {
    return false;
  }
  const int64_t raw = fl_value_get_int(val);
  if (raw < min_val || raw > max_val) {
    return false;
  }
  *out = static_cast<gint>(raw);
  return true;
}

static GdkWindowEdge parse_resize_edge(const char* edge_name) {
  if (edge_name == nullptr) return GDK_WINDOW_EDGE_SOUTH_EAST;
  if (std::strcmp(edge_name, "north") == 0) return GDK_WINDOW_EDGE_NORTH;
  if (std::strcmp(edge_name, "south") == 0) return GDK_WINDOW_EDGE_SOUTH;
  if (std::strcmp(edge_name, "east") == 0) return GDK_WINDOW_EDGE_EAST;
  if (std::strcmp(edge_name, "west") == 0) return GDK_WINDOW_EDGE_WEST;
  if (std::strcmp(edge_name, "northWest") == 0) return GDK_WINDOW_EDGE_NORTH_WEST;
  if (std::strcmp(edge_name, "northEast") == 0) return GDK_WINDOW_EDGE_NORTH_EAST;
  if (std::strcmp(edge_name, "southWest") == 0) return GDK_WINDOW_EDGE_SOUTH_WEST;
  return GDK_WINDOW_EDGE_SOUTH_EAST;
}

static void get_pointer_root_coords(GtkWindow* window,
                                    gint* root_x,
                                    gint* root_y) {
  *root_x = 0;
  *root_y = 0;
  GdkWindow* gdk_win = gtk_widget_get_window(GTK_WIDGET(window));
  if (gdk_win == nullptr) return;
  GdkDisplay* display = gdk_window_get_display(gdk_win);
  if (display == nullptr) return;
  GdkSeat* seat = gdk_display_get_default_seat(display);
  if (seat == nullptr) return;
  GdkDevice* pointer = gdk_seat_get_pointer(seat);
  if (pointer == nullptr) return;
  gdk_device_get_position(pointer, nullptr, root_x, root_y);
}

static void window_method_call_cb(FlMethodChannel* channel,
                                  FlMethodCall* method_call,
                                  gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  GtkWindow* window = self->main_window;
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);

  g_autoptr(FlMethodResponse) response = nullptr;

  if (std::strcmp(method, "getCapabilities") == 0) {
    const bool x11 = is_confirmed_x11_backend();
    const char* session = detect_session_type();
    g_autoptr(FlValue) result = fl_value_new_map();
    fl_value_set_string_take(result, "sessionType",
                             fl_value_new_string(session));
    fl_value_set_string_take(result, "canResize", fl_value_new_bool(TRUE));
    fl_value_set_string_take(result, "canCustomChrome",
                             fl_value_new_bool(TRUE));
    fl_value_set_string_take(result, "canPosition", fl_value_new_bool(x11));
    fl_value_set_string_take(result, "canAlwaysOnTop", fl_value_new_bool(x11));
    fl_value_set_string_take(result, "canTransparency",
                             fl_value_new_bool(FALSE));
    fl_value_set_string_take(result, "canSystemTray",
                             fl_value_new_bool(FALSE));
    fl_value_set_string_take(result, "canAutoStart", fl_value_new_bool(TRUE));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (window == nullptr) {
    response = FL_METHOD_RESPONSE(
        fl_method_error_response_new("NO_WINDOW", "Main window unavailable",
                                     nullptr));
  } else if (std::strcmp(method, "setDecorated") == 0) {
    gboolean decorated = TRUE;
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* v = fl_value_lookup_string(args, "decorated");
      if (v != nullptr && fl_value_get_type(v) == FL_VALUE_TYPE_BOOL) {
        decorated = fl_value_get_bool(v);
      }
    }
    gtk_window_set_decorated(window, decorated);
    g_autoptr(FlValue) result = fl_value_new_bool(TRUE);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (std::strcmp(method, "minimize") == 0) {
    gtk_window_iconify(window);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "toggleMaximize") == 0) {
    const gboolean currently_max = gtk_window_is_maximized(window);
    if (currently_max) {
      gtk_window_unmaximize(window);
    } else {
      gtk_window_maximize(window);
    }
    g_autoptr(FlValue) result = fl_value_new_bool(!currently_max);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (std::strcmp(method, "isMaximized") == 0) {
    g_autoptr(FlValue) result =
        fl_value_new_bool(gtk_window_is_maximized(window));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (std::strcmp(method, "close") == 0) {
    gtk_window_close(window);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "setSize") == 0) {
    if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new(
          "INVALID_ARGS", "setSize requires a map argument", nullptr));
    } else {
      gint width = 0;
      gint height = 0;
      const bool valid_wh =
          extract_bounded_int(args, "width", kMinWindowDim, kMaxWindowDim,
                              &width) &&
          extract_bounded_int(args, "height", kMinWindowDim, kMaxWindowDim,
                              &height);
      if (!valid_wh) {
        response = FL_METHOD_RESPONSE(fl_method_error_response_new(
            "INVALID_ARGS",
            "setSize requires integer width and height within valid bounds",
            nullptr));
      } else {
        FlValue* mw_val = fl_value_lookup_string(args, "minWidth");
        FlValue* mh_val = fl_value_lookup_string(args, "minHeight");
        bool valid_min = true;
        gint min_w = 0;
        gint min_h = 0;
        const bool has_min = (mw_val != nullptr || mh_val != nullptr);
        if (has_min) {
          valid_min =
              extract_bounded_int(args, "minWidth", kMinWindowDim, width,
                                  &min_w) &&
              extract_bounded_int(args, "minHeight", kMinWindowDim, height,
                                  &min_h);
        }
        if (!valid_min) {
          response = FL_METHOD_RESPONSE(fl_method_error_response_new(
              "INVALID_ARGS",
              "setSize minWidth/minHeight must be valid integers <= size",
              nullptr));
        } else {
          if (has_min) {
            GdkGeometry hints;
            hints.min_width = min_w;
            hints.min_height = min_h;
            gtk_window_set_geometry_hints(window, nullptr, &hints,
                                          GDK_HINT_MIN_SIZE);
          }
          if (gtk_window_is_maximized(window)) {
            gtk_window_unmaximize(window);
          }
          gtk_window_resize(window, width, height);
          response =
              FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
        }
      }
    }
  } else if (std::strcmp(method, "getSize") == 0) {
    gint width = 0;
    gint height = 0;
    gtk_window_get_size(window, &width, &height);
    g_autoptr(FlValue) result = fl_value_new_map();
    fl_value_set_string_take(result, "width", fl_value_new_int(width));
    fl_value_set_string_take(result, "height", fl_value_new_int(height));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (std::strcmp(method, "startDragMove") == 0) {
    gint root_x = 0;
    gint root_y = 0;
    get_pointer_root_coords(window, &root_x, &root_y);
    gtk_window_begin_move_drag(window, 1, root_x, root_y,
                               gtk_get_current_event_time());
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "startResizeDrag") == 0) {
    const char* edge_name = nullptr;
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* edge_val = fl_value_lookup_string(args, "edge");
      if (edge_val != nullptr &&
          fl_value_get_type(edge_val) == FL_VALUE_TYPE_STRING) {
        edge_name = fl_value_get_string(edge_val);
      }
    }
    gint root_x = 0;
    gint root_y = 0;
    get_pointer_root_coords(window, &root_x, &root_y);
    gtk_window_begin_resize_drag(window, parse_resize_edge(edge_name), 1,
                                 root_x, root_y, gtk_get_current_event_time());
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "setAlwaysOnTop") == 0) {
    if (!is_confirmed_x11_backend()) {
      g_autoptr(FlValue) result = fl_value_new_bool(FALSE);
      response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
    } else if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new(
          "INVALID_ARGS", "setAlwaysOnTop requires a map argument", nullptr));
    } else {
      FlValue* v = fl_value_lookup_string(args, "enabled");
      if (v == nullptr || fl_value_get_type(v) != FL_VALUE_TYPE_BOOL) {
        response = FL_METHOD_RESPONSE(fl_method_error_response_new(
            "INVALID_ARGS", "setAlwaysOnTop requires boolean enabled",
            nullptr));
      } else {
        gtk_window_set_keep_above(window, fl_value_get_bool(v));
        g_autoptr(FlValue) result = fl_value_new_bool(TRUE);
        response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
      }
    }
  } else if (std::strcmp(method, "setPosition") == 0) {
    if (!is_confirmed_x11_backend()) {
      g_autoptr(FlValue) result = fl_value_new_bool(FALSE);
      response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
    } else if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new(
          "INVALID_ARGS", "setPosition requires a map argument", nullptr));
    } else {
      gint x = 0;
      gint y = 0;
      if (!extract_bounded_int(args, "x", kMinWindowCoord, kMaxWindowCoord,
                               &x) ||
          !extract_bounded_int(args, "y", kMinWindowCoord, kMaxWindowCoord,
                               &y)) {
        response = FL_METHOD_RESPONSE(fl_method_error_response_new(
            "INVALID_ARGS",
            "setPosition requires integer x and y within valid bounds",
            nullptr));
      } else {
        gtk_window_move(window, x, y);
        g_autoptr(FlValue) result = fl_value_new_bool(TRUE);
        response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
      }
    }
  } else if (std::strcmp(method, "getPosition") == 0) {
    if (!is_confirmed_x11_backend()) {
      response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
    } else {
      gint x = 0;
      gint y = 0;
      gtk_window_get_position(window, &x, &y);
      g_autoptr(FlValue) result = fl_value_new_map();
      fl_value_set_string_take(result, "x", fl_value_new_int(x));
      fl_value_set_string_take(result, "y", fl_value_new_int(y));
      response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
    }
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  fl_method_call_respond(method_call, response, nullptr);
}

// Called when the top-level GTK window is destroyed.
static void window_destroy_cb(GtkWidget* widget, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (self->main_window == GTK_WINDOW(widget)) {
    self->main_window = nullptr;
  }
}

// Called when GTK window state changes (e.g. minimized/iconified).
static gboolean window_state_event_cb(GtkWidget* widget,
                                      GdkEventWindowState* event,
                                      gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (self->window_channel == nullptr) return FALSE;
  if ((event->changed_mask & GDK_WINDOW_STATE_ICONIFIED) != 0) {
    const gboolean iconified =
        (event->new_window_state & GDK_WINDOW_STATE_ICONIFIED) != 0;
    g_autoptr(FlValue) args = fl_value_new_map();
    fl_value_set_string_take(args, "minimized", fl_value_new_bool(iconified));
    fl_method_channel_invoke_method(self->window_channel, "onWindowStateChanged",
                                    args, nullptr, nullptr, nullptr);
  }
  return FALSE;
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->main_window = window;
  g_signal_connect(window, "destroy", G_CALLBACK(window_destroy_cb), self);
  g_signal_connect(window, "window-state-event",
                   G_CALLBACK(window_state_event_cb), self);
  gtk_window_set_default_size(window, 1080, 790);
  gtk_window_set_title(window, "Pulse X");
  gtk_window_set_icon_name(window, "pulse-x");

  GdkGeometry min_hints;
  min_hints.min_width = 520;
  min_hints.min_height = 210;
  gtk_window_set_geometry_hints(window, nullptr, &min_hints, GDK_HINT_MIN_SIZE);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#040704");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Register lightweight native window capability channel (`pulse_x/window`).
  FlEngine* engine = fl_view_get_engine(view);
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(engine);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->window_channel = fl_method_channel_new(
      messenger, "pulse_x/window", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->window_channel, window_method_call_cb, self, nullptr);

  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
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
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GApplication::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  if (self->window_channel != nullptr) {
    fl_method_channel_set_method_call_handler(self->window_channel, nullptr,
                                              nullptr, nullptr);
  }
  g_clear_object(&self->window_channel);
  self->main_window = nullptr;
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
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

static void my_application_init(MyApplication* self) {
  self->main_window = nullptr;
  self->window_channel = nullptr;
}

MyApplication* my_application_new() {
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
