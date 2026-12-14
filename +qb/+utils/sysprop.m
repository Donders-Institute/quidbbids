function val = sysprop(name)
%SYSPROP Java system property with a fallback for when no Java runtime is available.
% VAL = SYSPROP(NAME) returns the value of the Java system property NAME, e.g. 'user.home'.
% Falls back to environment variables in deployed (MCR) mode or when MATLAB runs without a JVM.

if isdeployed || ~usejava('jvm')
    switch name
        case 'user.home'
            if ispc, val = getenv("USERPROFILE");
            else,    val = getenv("HOME");
            end
        case 'user.name'
            if ispc, val = getenv("USERNAME");
            else,    val = getenv("USER");
            end
        otherwise
            val = getenv(upper(strrep(name, '.', '_')));
    end
else
    val = char(java.lang.System.getProperty(name));
end
