import React, { useState } from 'react';
import { Alert, StyleSheet, View, TextInput, TouchableOpacity, Text, KeyboardAvoidingView, Platform } from 'react-native';
import { supabase } from './supabase';
import { LinearGradient } from 'expo-linear-gradient';
import { BlurView } from 'expo-blur';
import { Ionicons } from '@expo/vector-icons';

export default function Auth() {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [loading, setLoading] = useState(false);
  const [isLogin, setIsLogin] = useState(true);

  async function signInWithEmail() {
    setLoading(true);
    const { error } = await supabase.auth.signInWithPassword({ email, password });
    if (error) Alert.alert('Login Failed', error.message);
    setLoading(false);
  }

  async function signUpWithEmail() {
    setLoading(true);
    const { error } = await supabase.auth.signUp({ email, password });
    if (error) Alert.alert('Signup Failed', error.message);
    else Alert.alert('Success', 'Check your email for the confirmation link!');
    setLoading(false);
  }

  // --- FORGOT PASSWORD LOGIC ---
  async function handleForgotPassword() {
    if (!email) {
      Alert.alert('Hold on', 'Please type your email address into the box first, then press Forgot Password.');
      return;
    }
    setLoading(true);
    // On web the recovery link returns to this site (Supabase detects the recovery
    // token in the URL). On iPhone/Android it opens the app via the `sippy` URL scheme.
    const redirectTo = Platform.OS === 'web' && typeof window !== 'undefined'
      ? window.location.origin
      : 'sippy://reset-password';
    const { error } = await supabase.auth.resetPasswordForEmail(email, { redirectTo });
    if (error) Alert.alert('Error', error.message);
    else Alert.alert('Sent!', 'Check your email for password reset instructions. Open the link on this device to set a new password.');
    setLoading(false);
  }

  return (
    <LinearGradient colors={['#e0f2fe', '#bae6fd']} style={styles.container}>
      <KeyboardAvoidingView behavior={Platform.OS === 'ios' ? 'padding' : 'height'} style={styles.inner}>
        
        <View style={styles.headerContainer}>
          <View style={styles.iconWrapper}>
            <Ionicons name="water" size={60} color="#0ea5e9" />
          </View>
          <Text style={styles.title}>Sippy</Text>
          <Text style={styles.subtitle}>{isLogin ? 'Welcome back' : 'Create your oasis'}</Text>
        </View>

        <BlurView intensity={60} tint="light" style={styles.card}>
          <TextInput
            style={styles.input}
            onChangeText={(text) => setEmail(text)}
            value={email}
            placeholder="email@address.com"
            placeholderTextColor="rgba(12, 74, 110, 0.5)"
            autoCapitalize={'none'}
            keyboardType="email-address"
          />
          <TextInput
            style={styles.input}
            onChangeText={(text) => setPassword(text)}
            value={password}
            secureTextEntry={true}
            placeholder="Password"
            placeholderTextColor="rgba(12, 74, 110, 0.5)"
            autoCapitalize={'none'}
          />

          <TouchableOpacity 
            style={[styles.mainButton, loading && { opacity: 0.7 }]} 
            disabled={loading} 
            onPress={isLogin ? signInWithEmail : signUpWithEmail}
          >
            <Text style={styles.mainButtonText}>{isLogin ? 'Sign In' : 'Sign Up'}</Text>
          </TouchableOpacity>

          <View style={styles.footerLinks}>
            <TouchableOpacity onPress={() => setIsLogin(!isLogin)} disabled={loading}>
              <Text style={styles.switchText}>
                {isLogin ? "Don't have an account? Sign Up" : "Already have an account? Sign In"}
              </Text>
            </TouchableOpacity>

            {/* ONLY SHOW FORGOT PASSWORD ON THE LOGIN SCREEN */}
            {isLogin && (
              <TouchableOpacity onPress={handleForgotPassword} disabled={loading} style={{ marginTop: 20 }}>
                <Text style={styles.forgotText}>Forgot Password?</Text>
              </TouchableOpacity>
            )}
          </View>
        </BlurView>

      </KeyboardAvoidingView>
    </LinearGradient>
  );
}

// Shown after the user opens a password-recovery link (Supabase PASSWORD_RECOVERY event
// on web, or the sippy://reset-password deep link on iPhone/Android).
export function SetNewPassword({ onSuccess, onCancel }) {
  const [newPassword, setNewPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [loading, setLoading] = useState(false);

  async function handleUpdatePassword() {
    if (newPassword.length < 6) {
      Alert.alert('Password Too Short', 'Your new password must be at least 6 characters long.');
      return;
    }
    if (newPassword !== confirmPassword) {
      Alert.alert('Passwords Do Not Match', 'Please type the same password in both boxes.');
      return;
    }
    setLoading(true);
    const { error } = await supabase.auth.updateUser({ password: newPassword });
    setLoading(false);
    if (error) {
      Alert.alert('Could Not Update Password', error.message);
      return;
    }
    Alert.alert('Password Updated', 'Your password has been changed.');
    if (onSuccess) onSuccess();
  }

  return (
    <LinearGradient colors={['#e0f2fe', '#bae6fd']} style={styles.container}>
      <KeyboardAvoidingView behavior={Platform.OS === 'ios' ? 'padding' : 'height'} style={styles.inner}>

        <View style={styles.headerContainer}>
          <View style={styles.iconWrapper}>
            <Ionicons name="lock-closed" size={54} color="#0ea5e9" />
          </View>
          <Text style={styles.title}>Sippy</Text>
          <Text style={styles.subtitle}>Set New Password</Text>
        </View>

        <BlurView intensity={60} tint="light" style={styles.card}>
          <Text style={styles.recoveryHint}>Choose a new password for your account (at least 6 characters).</Text>
          <TextInput
            style={styles.input}
            onChangeText={(text) => setNewPassword(text)}
            value={newPassword}
            secureTextEntry={true}
            placeholder="New Password"
            placeholderTextColor="rgba(12, 74, 110, 0.5)"
            autoCapitalize={'none'}
          />
          <TextInput
            style={styles.input}
            onChangeText={(text) => setConfirmPassword(text)}
            value={confirmPassword}
            secureTextEntry={true}
            placeholder="Confirm Password"
            placeholderTextColor="rgba(12, 74, 110, 0.5)"
            autoCapitalize={'none'}
          />

          <TouchableOpacity
            style={[styles.mainButton, loading && { opacity: 0.7 }]}
            disabled={loading}
            onPress={handleUpdatePassword}
          >
            <Text style={styles.mainButtonText}>{loading ? 'Updating...' : 'Update Password'}</Text>
          </TouchableOpacity>

          <View style={styles.footerLinks}>
            <TouchableOpacity onPress={onCancel} disabled={loading}>
              <Text style={styles.cancelText}>Cancel</Text>
            </TouchableOpacity>
          </View>
        </BlurView>

      </KeyboardAvoidingView>
    </LinearGradient>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1 },
  inner: { flex: 1, justifyContent: 'center', alignItems: 'center', padding: 20 },
  
  headerContainer: { alignItems: 'center', marginBottom: 40 },
  iconWrapper: { width: 100, height: 100, borderRadius: 50, backgroundColor: 'rgba(255,255,255,0.5)', alignItems: 'center', justifyContent: 'center', marginBottom: 20, shadowColor: '#0ea5e9', shadowOffset: { width: 0, height: 10 }, shadowOpacity: 0.2, shadowRadius: 20 },
  title: { fontSize: 42, fontWeight: '800', color: '#0c4a6e', letterSpacing: 1 },
  subtitle: { fontSize: 16, color: '#0c4a6e', opacity: 0.7, marginTop: 5, textTransform: 'uppercase', letterSpacing: 2 },
  
  card: { width: '100%', padding: 30, borderRadius: 35, overflow: 'hidden', borderColor: 'rgba(255,255,255,0.4)', borderWidth: 1 },
  input: { backgroundColor: 'rgba(255,255,255,0.5)', padding: 18, borderRadius: 20, marginBottom: 15, fontSize: 16, color: '#0c4a6e', fontWeight: '600' },
  
  mainButton: { backgroundColor: '#0ea5e9', padding: 18, borderRadius: 20, alignItems: 'center', marginTop: 10, shadowColor: '#0ea5e9', shadowOffset: { width: 0, height: 5 }, shadowOpacity: 0.3, shadowRadius: 10 },
  mainButtonText: { color: '#fff', fontSize: 18, fontWeight: 'bold', letterSpacing: 1 },
  
  footerLinks: { marginTop: 25, alignItems: 'center' },
  switchText: { color: '#0c4a6e', fontWeight: '600', fontSize: 14 },
  forgotText: { color: '#0c4a6e', opacity: 0.6, fontSize: 14, fontWeight: 'bold' },
  recoveryHint: { color: '#0c4a6e', fontSize: 14, fontWeight: '600', textAlign: 'center', marginBottom: 18, opacity: 0.8 },
  cancelText: { color: '#0c4a6e', opacity: 0.7, fontSize: 14, fontWeight: 'bold' }
});